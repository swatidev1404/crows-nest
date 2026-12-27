# Experimental Redscarf voice Lab

The normal Lab APK keeps Android's installed offline voices. An optional independent
Voice Lab APK uses Kitten Nano 0.8 INT8 via sherpa-onnx 2.0.4, with the MIT Dart
phonemize frontend and four male voices (speaker IDs 0, 2, 4, 6). This is an
experimental English-only integration, not an LLM, voice cloning or online service.

Android preview builds both APKs on main. To reproduce Voice Lab locally, use a **clean, disposable checkout**:
```sh
python3 tools/prepare_kitten_voice.py
flutter pub get
flutter test
flutter build apk --release --flavor lab --target-platform android-arm64
```
The script fetches the pinned, checksum-verified upstream model archive, extracts
only the model, voices, tokens, and license/readme, and switches the Lab application
ID to `com.example.crows_nest.lab.voice` so it installs alongside the ordinary Lab.
It does not change the source branch or download anything on the phone. Do not commit
the generated assets, pubspec changes or generated service in the normal checkout.

Try typed fictional messages in airplane mode: enable spoken replies, hear the
Captain, use Try next voice to cycle the male voices, and test mute. Verify that
the optional engine actually speaks and does not fall back to Android TTS; measure
inference time, APK size, and pronunciation of timings and task names before release.
A synthesis failure falls back to the installed offline Android engine. The regular
Android build remains unchanged. The voice choice is stored in app settings.

Sources: [Kitten model](https://huggingface.co/KittenML/kitten-tts-nano-0.8-int8)
(Apache-2.0); [model conversion and speaker IDs](https://k2-fsa.github.io/sherpa/onnx/tts/all/English/kitten-nano-en-v0_8-int8.html);
[sherpa-onnx](https://pub.dev/packages/sherpa_onnx/versions/2.0.4) (Apache-2.0);
[Dart phonemize](https://pub.dev/packages/phonemize) (MIT).
Review all transitive notices before distributing a voice APK. The GPL eSpeak data
from the converted archive is intentionally not included; use the separate Dart
phonemizer and verify pronunciation. Android device performance, build size and
voice quality remain to be verified.
