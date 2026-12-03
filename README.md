# bigwave

A big sinewave generator, for creating a music.

## Packages

- `packages/bigwave` (`bigwave`): `Wave` and the Cabal hooks which generate files
- `packages/bigwave-wav` (`bigwave-wav`): WAV encoder (16-bit PCM)
- `packages/example-sine-wave` (`sine-wave`): example which generates `sample.wav` during build

## Generating a WAV file at build time

Define a `Bigwave.Wave` in the library of your package, and register it in `SetupHooks.hs`:

```haskell
setupHooks :: SetupHooks
setupHooks = addWave "SineWave" "gen" "sample.wav" Pcm16
```

The package needs `build-type: Hooks`, `bigwave` in `setup-depends` and `build-depends`, and the module
`BigwaveGenerated.SampleWav` (the file name in camel case) in `other-modules` and `autogen-modules`. See
`packages/example-sine-wave` for a complete package, and `Bigwave.Hooks` for the limitations.

The WAV file is installed into the data directory of the package:

```bash
nix build .#sine-wave
find -L result/share -name sample.wav
```

## Development

```bash
nix develop -c cabal test all
nix flake check
```
