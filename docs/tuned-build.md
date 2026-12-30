# A build for your own PC

Published builds run on every processor with AVX2 (`x86-64-v3`). A build for one PC can go further in two ways. Both are
options of `scripts\build-release.ps1`; without them it builds what it always did.

Both speed up **processor** work only. When the graphics card is the limit (F9 shows it near 100 %), they change little,
and the settings that matter are the upscaler mode and ray tracing. Neither has been measured in the game yet: compare
as [below](#did-it-help).

## Before the first build

You need what the README lists under *Building from Source*, and pnpm. Then, in the checkout, get Microsoft's Direct3D
runtime and unpack the list of pipelines. Without that list the first session of the native version stutters:

```powershell
.\scripts\get-runtimes.ps1 -Components D3D12
```

```powershell
New-Item -ItemType Directory -Force target | Out-Null
$from = [IO.Compression.GZipStream]::new([IO.File]::OpenRead("$PWD\.github\native-pipelines.gz"), [IO.Compression.CompressionMode]::Decompress)
$to = [IO.File]::Create("$PWD\target\render.pipelines")
$from.CopyTo($to); $to.Dispose(); $from.Dispose()
$env:TEQUILA_NATIVE_LIST = "$PWD\target\render.pipelines"
```

The last line is needed again in every new PowerShell window. The closing line of the build says whether it carries the list.

## For your processor

```powershell
.\scripts\build-release.ps1 -Cpu znver3 -SkipInstaller -AllowDirty
```

`znver3` is Ryzen 5000 (5600X, 5700X, 5800X3D), `znver4` Ryzen 7000, `znver5` Ryzen 9000, `native` the PC that builds.
Expect a small gain: most hot loops choose AVX2 code when they run already.

**Do not share such a build.** It may crash at once on another processor, and the launcher's check looks for AVX2 only.

## From a profile of your own play (PGO)

The compiler lays the code out by what really runs. It takes two full builds with a play session between them.

1. Install LLVM's tools once:

   ```powershell
   rustup component add llvm-tools
   ```

2. Make the training build. It is slower than a normal one:

   ```powershell
   .\scripts\build-release.ps1 -Cpu znver3 -Pgo train -SkipInstaller -AllowDirty
   ```

3. Play it from `dist` for 15 to 30 minutes on this PC, in the version you use (Native or Classic), with your usual
   settings: drive through the city by day and by night, walk, go indoors. Leave through the game's own menu: Native writes
   its counts when it ends, Classic every 30 seconds.

4. Build again with the same `-Cpu` and `-Lto`:

   ```powershell
   .\scripts\build-release.ps1 -Cpu znver3 -Pgo use -SkipInstaller -AllowDirty
   ```

The counts are in `target\pgo`. A version that was not played is built without a profile, and the script says so. After
an update of the source, train again: changed code no longer fits the old counts.

## Did it help?

Install **VIrage** on the launcher's Runtimes page and run the same benchmark three times with each build, with the same
settings and nothing else open. Compare the 1 % low and the P99 frame time, not only the average. A difference smaller
than the one between runs of the same build is no difference.

A newer release that the launcher installs replaces your build.
