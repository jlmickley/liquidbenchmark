# LiquidVisionClassifier Image Benchmark UI Tests

Run from Xcode with the `LiquidVisionClassifier` scheme and a real device selected.

The UI test launches the app with:

```text
--ui-testing --image-benchmark-mode
```

The app then renders `ImageBenchmarkModeView`, which exposes the accessibility identifiers consumed by `ImageBenchmarkUITests.swift`.

Watch Xcode's test console for:

```text
IMAGE_BENCHMARK_RESULT ...
IMAGE_BENCHMARK_SUMMARY ...
```

The app also logs:

```text
IMAGE_BENCHMARK_APP_READY ...
IMAGE_BENCHMARK_APP_RESULT ...
```

Failures attach screenshots to the `.xcresult`.
