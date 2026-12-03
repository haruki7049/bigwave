-- | Waves and their output.
module Bigwave
  ( Wave (..),
    SampleFormat (..),
    WavError (..),
    writeWave,
  )
where

import Bigwave.Wav (SampleFormat (..), WavError (..), encodeWav)
import Control.Exception (throwIO)
import qualified Data.ByteString.Lazy as BL
import qualified Data.Vector.Unboxed as U
import Data.Word (Word16, Word32)

-- | An audio buffer. Samples are floating-point numbers, where @1.0@ is the
-- full scale.
data Wave a = Wave
  { -- | Samples, interleaved by channel
    waveSamples :: U.Vector a,
    -- | Sample rate in Hz
    waveSampleRate :: Word32,
    -- | Number of channels
    waveChannels :: Word16
  }
  deriving (Show, Eq)

-- | Write a wave to a WAV file. Throws 'WavError' if it cannot be encoded, and
-- then leaves the file untouched.
writeWave :: (RealFloat a, U.Unbox a) => FilePath -> SampleFormat -> Wave a -> IO ()
writeWave path format (Wave samples sampleRate channels) =
  either throwIO (BL.writeFile path) (encodeWav format sampleRate channels samples)
