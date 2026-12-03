{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE DisambiguateRecordFields #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE StaticPointers #-}

-- | Cabal hooks which generate WAV files while a package is built.
--
-- Before the main library of the package is built, a generator program is
-- compiled from the sources of that library and run. It writes the WAV file to
-- the autogen directory, and installing the package copies the file into its
-- data directory.
--
-- Cabal only runs a pre-build rule whose Haskell output is demanded. Hence the
-- package has to list the module @BigwaveGenerated.\<Name\>@ in both
-- @other-modules@ (or @exposed-modules@) and @autogen-modules@, where
-- @\<Name\>@ is the file name in camel case: @sample.wav@ gives
-- @BigwaveGenerated.SampleWav@.
--
-- The generator is compiled with the Haskell source directories, dependencies,
-- language, extensions and GHC options of the library. C sources and
-- preprocessed modules of the library are not available to it.
module Bigwave.Hooks
  ( addWave,
    SampleFormat (..),
    generatedModuleName,
  )
where

import Bigwave.Wav (SampleFormat (..))
import Control.Monad (unless)
import Control.Monad.IO.Class (liftIO)
import Data.Char (isAlphaNum, isAscii, toUpper)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Word (Word64)
import Distribution.Pretty (prettyShow)
import Distribution.Simple.Compiler (CompilerFlavor (GHC), PackageDBX (..))
import Distribution.Simple.LocalBuildInfo
  ( InstallDirs (datadir),
    absoluteComponentInstallDirs,
    withPackageDB,
  )
import Distribution.Simple.Program (ghcProgram, programPath, requireProgram)
import Distribution.Simple.Setup (fromFlag)
import Distribution.Simple.SetupHooks hiding ((</>))
import Distribution.Types.BuildInfo (hcOptions)
import Distribution.Utils.ShortText (toShortText)
import Distribution.Verbosity (normal)
import GHC.Clock (getMonotonicTimeNSec)
import GHC.Generics (Generic)
import System.Directory (copyFile, createDirectoryIfMissing, doesFileExist, removePathForcibly)
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.Process (callProcess)

-- | Generate a WAV file from a wave defined in the main library of the package,
-- and install it into the data directory of the package.
--
-- > setupHooks = addWave "SineWave" "gen" "sample.wav" Pcm16
addWave ::
  -- | Module of the library which exports the wave
  String ->
  -- | Name of a value of type @Bigwave.Wave a@ in that module
  String ->
  -- | Name of the WAV file, without directories
  FilePath ->
  -- | Encoding of the samples
  SampleFormat ->
  SetupHooks
addWave moduleName valueName fileName format =
  noSetupHooks
    { buildHooks =
        noBuildHooks
          { preBuildComponentRules =
              Just (rules (static ()) (waveRules (moduleName, valueName, fileName, show format)))
          },
      installHooks =
        noInstallHooks {installComponentHook = Just (installWave fileName)}
    }

-- | The autogen module which stands for the generation of a WAV file.
generatedModuleName :: FilePath -> String
generatedModuleName fileName = "BigwaveGenerated." ++ concatMap capitalize (parts fileName)
  where
    parts s = case dropWhile (not . isWordChar) s of
      "" -> []
      rest -> let (part, others) = span isWordChar rest in part : parts others
    isWordChar c = isAscii c && isAlphaNum c
    capitalize (c : cs) = toUpper c : cs
    capitalize [] = []

-- | The module, the value, the file name and the shown 'SampleFormat'.
type WaveSpec = (String, String, FilePath, String)

-- | Argument of the generation rule.
data GenerateInput = GenerateInput
  { inputGhc :: FilePath,
    inputGhcArgs :: [String],
    inputSpec :: WaveSpec,
    inputAutogenDir :: FilePath,
    inputWorkDir :: FilePath,
    -- | Differs on every build. The wave may depend on any source of the
    -- library or of its dependencies, so the rule is never considered up to date.
    inputTime :: Word64
  }
  deriving (Show, Eq, Generic, Binary)

isMainLibrary :: Component -> Bool
isMainLibrary (CLib lib) = libName lib == LMainLibName
isMainLibrary _ = False

waveRules :: WaveSpec -> PreBuildComponentInputs -> RulesM ()
waveRules spec@(_, _, fileName, _) PreBuildComponentInputs {localBuildInfo = lbi, targetInfo = target} =
  case targetComponent target of
    found@(CLib lib) | isMainLibrary found -> do
      unless (takeFileName fileName == fileName && not (null (generatedSuffix fileName))) $
        liftIO (fail ("addWave: not a file name: " ++ show fileName))
      let clbi = targetCLBI target
          info = libBuildInfo lib
          autogenDir = autogenComponentModulesDir lbi clbi
          autogenPath = interpretSymbolicPathLBI lbi autogenDir
          sourceDirs = case map getSymbolicPath (hsSourceDirs info) of
            [] -> ["."]
            dirs -> dirs
          sourcePath = interpretSymbolicPathLBI lbi . makeRelativePathEx
          packageDbFlag GlobalPackageDB = ["-global-package-db"]
          packageDbFlag UserPackageDB = ["-user-package-db"]
          packageDbFlag (SpecificPackageDB db) = ["-package-db", interpretSymbolicPathLBI lbi db]
          ghcArgs =
            ["-clear-package-db"]
              ++ concatMap packageDbFlag (withPackageDB lbi)
              ++ ["-hide-all-packages"]
              ++ concatMap (\(unit, _) -> ["-package-id", prettyShow unit]) (componentPackageDeps clbi)
              ++ ["-X" ++ prettyShow language | Just language <- [defaultLanguage info]]
              ++ ["-X" ++ prettyShow extension | extension <- defaultExtensions info]
              ++ hcOptions GHC info
              ++ ["-i"]
              ++ ["-i" ++ sourcePath dir | dir <- sourceDirs]
              ++ ["-i" ++ autogenPath]
      (ghc, _) <-
        liftIO (requireProgram (mkVerbosity defaultVerbosityHandles normal) ghcProgram (withPrograms lbi))
      time <- liftIO getMonotonicTimeNSec
      let input =
            GenerateInput
              { inputGhc = programPath ghc,
                inputGhcArgs = ghcArgs,
                inputSpec = spec,
                inputAutogenDir = autogenPath,
                inputWorkDir =
                  interpretSymbolicPathLBI lbi (componentBuildDir lbi clbi) </> "bigwave" </> fileName,
                inputTime = time
              }
          output = Location autogenDir . makeRelativePathEx
      registerRule_ (toShortText ("bigwave:" ++ fileName)) $
        staticRule
          (mkCommand (static Dict) (static generate) input)
          []
          (output (moduleSourcePath fileName) :| [output fileName])
    _ -> pure ()
  where
    generatedSuffix = drop (length ("BigwaveGenerated." :: String)) . generatedModuleName

-- | The path of the autogen module of a WAV file.
moduleSourcePath :: FilePath -> FilePath
moduleSourcePath fileName = map dotToSlash (generatedModuleName fileName) ++ ".hs"
  where
    dotToSlash c = if c == '.' then '/' else c

-- | Compile and run the generator program, then write the autogen module.
generate :: GenerateInput -> IO ()
generate input = do
  let (moduleName, valueName, fileName, format) = inputSpec input
      autogenDir = inputAutogenDir input
      workDir = inputWorkDir input
      wavFile = autogenDir </> fileName
      moduleFile = autogenDir </> moduleSourcePath fileName
      mainFile = workDir </> "Main.hs"
      generator = workDir </> "generator"
  -- Remove old outputs so that a failed run cannot leave stale files behind.
  mapM_ removePathForcibly [wavFile, moduleFile]
  createDirectoryIfMissing True workDir
  createDirectoryIfMissing True (takeDirectory moduleFile)
  writeFile mainFile $
    unlines
      [ "module Main (main) where",
        "",
        "import qualified Bigwave",
        "import qualified " ++ moduleName ++ " as User",
        "",
        "main :: IO ()",
        "main = Bigwave.writeWave " ++ show wavFile ++ " Bigwave." ++ format ++ " User." ++ valueName
      ]
  callProcess
    (inputGhc input)
    (inputGhcArgs input ++ ["--make", "-outputdir", workDir, "-o", generator, mainFile])
  callProcess generator []
  writeFile moduleFile $
    unlines
      [ "-- | Generated by @Bigwave.Hooks@ together with @" ++ fileName ++ "@.",
        "module " ++ generatedModuleName fileName ++ " () where"
      ]

-- | Copy a generated WAV file into the data directory of the package.
installWave :: FilePath -> InstallComponentInputs -> IO ()
installWave fileName InstallComponentInputs {localBuildInfo = lbi, targetInfo = target, copyFlags = flags}
  | isMainLibrary (targetComponent target) = do
      let clbi = targetCLBI target
          source = interpretSymbolicPathLBI lbi (autogenComponentModulesDir lbi clbi) </> fileName
          destination =
            datadir
              ( absoluteComponentInstallDirs
                  (localPkgDescr lbi)
                  lbi
                  (componentUnitId clbi)
                  (fromFlag (copyDest flags))
              )
      generated <- doesFileExist source
      unless generated . fail $
        "addWave: "
          ++ fileName
          ++ " was not generated. List the module "
          ++ generatedModuleName fileName
          ++ " in the modules and the autogen-modules of the library."
      createDirectoryIfMissing True destination
      copyFile source (destination </> fileName)
  | otherwise = pure ()
