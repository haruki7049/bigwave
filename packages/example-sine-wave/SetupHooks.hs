-- | Generates @sample.wav@ while the package is built.
module SetupHooks (setupHooks) where

import Bigwave.Hooks (SampleFormat (..), addWave)
import Distribution.Simple.SetupHooks (SetupHooks)

setupHooks :: SetupHooks
setupHooks = addWave "SineWave" "gen" "sample.wav" Pcm16
