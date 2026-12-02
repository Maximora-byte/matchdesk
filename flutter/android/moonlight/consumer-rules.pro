# Native entry points and reflective provider registrations from Moonlight Android v12.2.
-keep class com.limelight.binding.input.evdev.* { *; }
-keep class com.limelight.nvstream.jni.* { *; }

-keep class sun.misc.Unsafe { *; }
-dontwarn java.nio.file.*
-dontwarn org.codehaus.mojo.animal_sniffer.IgnoreJRERequirement
-dontwarn okio.**

-keep class org.bouncycastle.jcajce.provider.asymmetric.* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.util.* { *; }
-keep class org.bouncycastle.jcajce.provider.asymmetric.rsa.* { *; }
# Bouncy Castle resolves this JCA provider implementation by class name.
-keep class org.bouncycastle.jcajce.provider.asymmetric.x509.CertificateFactory { public <init>(); }
-keep class org.bouncycastle.jcajce.provider.digest.** { *; }
-keep class org.bouncycastle.jcajce.provider.symmetric.** { *; }
-keep class org.bouncycastle.jcajce.spec.* { *; }
-keep class org.bouncycastle.jce.** { *; }
-dontwarn javax.naming.**

-dontwarn javax.jmdns.impl.DNSCache
-dontwarn org.slf4j.**
