module Main (main) where

import Bigwave (SampleFormat (..), WavError (..), Wave (..), writeWave)
import Bigwave.Hooks (generatedModuleName)
import qualified Data.ByteString as BS
import qualified Data.Vector.Unboxed as U
import System.Directory (doesFileExist)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Hspec

main :: IO ()
main = hspec $ do
  describe "writeWave" $ do
    it "writes a WAV file" $
      withSystemTempDirectory "bigwave" $ \dir -> do
        let path = dir </> "stereo.wav"
        writeWave path Pcm16 (Wave (U.fromList [0, 0.5 :: Double]) 44100 2)
        contents <- BS.readFile path
        BS.length contents `shouldBe` 48
        BS.drop 44 contents `shouldBe` BS.pack [0, 0, 0, 64]

    it "throws and writes nothing for a non-finite sample" $
      withSystemTempDirectory "bigwave" $ \dir -> do
        let path = dir </> "nan.wav"
        writeWave path Pcm16 (Wave (U.fromList [0 / 0 :: Double]) 44100 1)
          `shouldThrow` (== NonFiniteSample 0)
        doesFileExist path `shouldReturn` False

  describe "generatedModuleName" $
    it "turns a file name into a module name" $ do
      generatedModuleName "sample.wav" `shouldBe` "BigwaveGenerated.SampleWav"
      generatedModuleName "kick-drum_2.wav" `shouldBe` "BigwaveGenerated.KickDrum2Wav"
