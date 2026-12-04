-- | Encoder of WAV files.
--
-- Out-of-range and non-finite samples are treated as in lightmix: PCM clamps
-- finite samples to @[-1.0, 1.0]@, and rejects @NaN@ and infinite ones.
module Bigwave.Wav
  ( SampleFormat (..),
    WavError (..),
    encodeWav,
  )
where

import Control.Exception (Exception)
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Lazy as BL
import Data.Int (Int16)
import qualified Data.Vector.Unboxed as U
import Data.Word (Word16, Word32)

-- | Encoding of the samples in a WAV file.
data SampleFormat
  = -- | Signed 16-bit integer PCM
    Pcm16
  deriving (Show, Eq)

-- | Why a WAV file cannot be encoded.
data WavError
  = -- | The sample rate is zero, or its byte rate does not fit the header
    InvalidSampleRate Word32
  | -- | The channel count is zero, or its block size does not fit the header
    InvalidChannels Word16
  | -- | The number of samples is not a multiple of the channel count
    IncompleteFrame Int Word16
  | -- | The sample at this index is @NaN@ or infinite
    NonFiniteSample Int
  | -- | The data does not fit the 32-bit sizes of a RIFF file
    TooManySamples Int
  deriving (Show, Eq)

instance Exception WavError

-- | Encode interleaved samples, where @1.0@ is the full scale.
encodeWav ::
  (RealFloat a, U.Unbox a) =>
  SampleFormat ->
  -- | Sample rate in Hz
  Word32 ->
  -- | Number of channels
  Word16 ->
  -- | Interleaved samples
  U.Vector a ->
  Either WavError BL.ByteString
encodeWav Pcm16 sampleRate channels samples
  | channels == 0 || blockAlign > toInteger (maxBound :: Word16) =
      Left (InvalidChannels channels)
  | sampleRate == 0 || byteRate > maxWord32 =
      Left (InvalidSampleRate sampleRate)
  | count `rem` fromIntegral channels /= 0 =
      Left (IncompleteFrame count channels)
  | riffSize > maxWord32 = Left (TooManySamples count)
  | Just index <- U.findIndex nonFinite samples = Left (NonFiniteSample index)
  | otherwise = Right (B.toLazyByteString (header <> body))
  where
    count = U.length samples
    blockAlign = toInteger channels * bytesPerSample
    byteRate = toInteger sampleRate * blockAlign
    dataSize = toInteger count * bytesPerSample
    -- Everything after the RIFF size field: "WAVE", the fmt chunk and the data
    -- chunk with its header
    riffSize = 36 + dataSize
    maxWord32 = toInteger (maxBound :: Word32)
    nonFinite x = isNaN x || isInfinite x
    header =
      B.string7 "RIFF"
        <> B.word32LE (fromInteger riffSize)
        <> B.string7 "WAVE"
        <> B.string7 "fmt "
        <> B.word32LE 16
        <> B.word16LE 1 -- integer PCM
        <> B.word16LE channels
        <> B.word32LE sampleRate
        <> B.word32LE (fromInteger byteRate)
        <> B.word16LE (fromInteger blockAlign)
        <> B.word16LE (fromInteger (bytesPerSample * 8))
        <> B.string7 "data"
        <> B.word32LE (fromInteger dataSize)
    body = U.foldr (\x rest -> B.int16LE (quantize x) <> rest) mempty samples

bytesPerSample :: Integer
bytesPerSample = 2

-- | Scale a finite sample to a 16-bit code, clamping it to @+-32767@ and
-- rounding ties away from zero.
quantize :: (RealFloat a) => a -> Int16
quantize x = fromIntegral (roundAway (max (-fullScale) (min fullScale scaled)))
  where
    fullScale = fromIntegral (maxBound :: Int16) :: Double
    -- Exact for a finite 'Float' or 'Double'
    scaled = uncurry encodeFloat (decodeFloat x) * fullScale
    roundAway :: Double -> Int
    roundAway y =
      let (whole, fraction) = properFraction y :: (Int, Double)
       in if abs fraction >= 0.5 then whole + round (signum fraction) else whole
