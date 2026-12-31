import com.android.aapt.Resources.XmlElement;
import com.android.aapt.Resources.XmlNode;
import java.util.zip.ZipFile;

class CheckManifest {
    static String attribute(XmlElement element, String name) {
        var attr = element.getAttributeList().stream()
            .filter(a -> a.getName().equals(name)).findFirst().orElseThrow();
        return attr.getValue().isEmpty()
            ? Integer.toString(attr.getCompiledItem().getPrim().getIntDecimalValue())
            : attr.getValue();
    }

    public static void main(String[] args) throws Exception {
        try (var zip = new ZipFile(args[0])) {
            var entry = zip.getEntry("base/manifest/AndroidManifest.xml");
            var manifest = XmlNode.parseFrom(zip.getInputStream(entry)).getElement();
            if (!attribute(manifest, "package").equals(args[1])) throw new AssertionError("package");
            boolean target = false;
            for (var node : manifest.getChildList()) {
                var child = node.getElement();
                if (child.getName().equals("uses-sdk")) {
                    if (!attribute(child, "minSdkVersion").equals("26")) throw new AssertionError("minSdk");
                    target = attribute(child, "targetSdkVersion").equals("36");
                }
                if (child.getName().startsWith("uses-permission")
                        && attribute(child, "name").equals("android.permission.INTERNET")) {
                    throw new AssertionError("INTERNET");
                }
            }
            if (!target) throw new AssertionError("targetSdk");
        }
    }
}
