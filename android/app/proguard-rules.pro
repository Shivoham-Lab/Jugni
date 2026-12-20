# ExtraFieldUtils registers handlers via Class.getConstructor().newInstance().
# R8 must retain the concrete classes and their public no-argument constructors.
-keep class * implements org.apache.commons.compress.archivers.zip.ZipExtraField {
    public <init>();
}
