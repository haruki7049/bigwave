module Main (main) where

import Bigwave.Wav (SampleFormat (..), WavError (..), encodeWav)
import qualified Data.ByteString.Lazy as BL
import qualified Data.Vector.Unboxed as U
import Test.Hspec

-- | The data chunk of a successfully encoded file, after the 44-byte header.
dataBytes :: [Double] -> Either WavError [Int]
dataBytes =
  fmap (map fromIntegral . BL.unpack . BL.drop 44)
    . encodeWav Pcm16 44100 1
    . U.fromList

-- | The 16-bit little-endian bytes of a code.
code :: Int -> [Int]
code n = let u = n `mod` 65536 in [u `mod` 256, u `div` 256]

main :: IO ()
main = hspec $ describe "encodeWav Pcm16" $ do
  it "writes the header of a PCM file" $
    fmap (BL.unpack . BL.take 44) (encodeWav Pcm16 44100 1 (U.fromList [0, 0 :: Double]))
      `shouldBe` Right
        ( concatMap
            (map (fromIntegral . fromEnum))
            [ "RIFF",
              "\40\0\0\0",
              "WAVEfmt ",
              "\16\0\0\0",
              "\1\0\1\0",
              "\68\172\0\0",
              "\136\88\1\0",
              "\2\0\16\0",
              "data",
              "\4\0\0\0"
            ]
        )

  it "scales samples to +-32767" $
    dataBytes [0, 1, -1, 0.75] `shouldBe` Right (concatMap code [0, 32767, -32767, 24575])

  it "rounds ties away from zero" $
    dataBytes [0.5, -0.5] `shouldBe` Right (concatMap code [16384, -16384])

  it "clamps finite samples out of range" $
    dataBytes [2, -2, 1.0e300] `shouldBe` Right (concatMap code [32767, -32767, 32767])

  it "rejects NaN" $
    dataBytes [0, 0 / 0] `shouldBe` Left (NonFiniteSample 1)

  it "rejects infinities" $ do
    dataBytes [1 / 0] `shouldBe` Left (NonFiniteSample 0)
    dataBytes [-(1 / 0)] `shouldBe` Left (NonFiniteSample 0)

  it "accepts Float samples" $
    encodeWav Pcm16 44100 1 (U.fromList [0.75 :: Float])
      `shouldBe` encodeWav Pcm16 44100 1 (U.fromList [0.75 :: Double])

  it "rejects zero channels" $
    encodeWav Pcm16 44100 0 (U.fromList [0 :: Double])
      `shouldBe` Left (InvalidChannels 0)

  it "rejects a zero sample rate" $
    encodeWav Pcm16 0 1 (U.fromList [0 :: Double])
      `shouldBe` Left (InvalidSampleRate 0)

  it "rejects an incomplete frame" $
    encodeWav Pcm16 44100 2 (U.fromList [0 :: Double])
      `shouldBe` Left (IncompleteFrame 1 2)
