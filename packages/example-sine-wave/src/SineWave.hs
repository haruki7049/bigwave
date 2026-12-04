-- | A sine wave of 440 Hz.
module SineWave (gen) where

import Bigwave (Wave (..))
import qualified Data.Vector.Unboxed as U
import Data.Word (Word32)

sampleRate :: Word32
sampleRate = 44100

frequency, amplitude :: Double
frequency = 440
amplitude = 0.75

-- | One second of the sine wave, in mono.
gen :: Wave Double
gen = Wave (U.generate (fromIntegral sampleRate) sample) sampleRate 1
  where
    sample n = amplitude * sin (2 * pi * frequency * fromIntegral n / fromIntegral sampleRate)
