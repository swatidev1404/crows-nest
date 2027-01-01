# LiteRT-LM calls back into Kotlin through JNI. Preserve the bridge in release APKs.
-keep class com.google.ai.edge.litertlm.** { *; }
