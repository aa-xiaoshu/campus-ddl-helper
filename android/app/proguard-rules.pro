# 仅内嵌中文与拉丁字母离线 OCR 模型；忽略未启用的天城文/日文/韩文可选模型类
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# 保护本应用入口、桌面小组件、Keystore/Tink 与 ML Kit 反射类
-keep class io.github.aaxiaoshu.campus_ddl.** { *; }
-keep class es.antonborri.home_widget.** { *; }
-keep class com.google.crypto.tink.** { *; }
-keep class androidx.security.** { *; }
-keep class com.google.mlkit.** { *; }
