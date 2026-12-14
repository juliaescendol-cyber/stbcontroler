import re
import sys

path, role = sys.argv[1], sys.argv[2]
s = open(path, encoding="utf-8").read()

perms = ["android.permission.INTERNET", "android.permission.ACCESS_NETWORK_STATE"]
features = []
app_attrs = ' android:usesCleartextTraffic="true"'
label = "STB Remote"

if role == "agent":
    label = "STB Agent"
    perms += [
        "android.permission.FOREGROUND_SERVICE",
        "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
        "android.permission.RECEIVE_BOOT_COMPLETED",
        "android.permission.WAKE_LOCK",
        "android.permission.POST_NOTIFICATIONS",
        "android.permission.ACCESS_WIFI_STATE",
    ]
    features += [
        '<uses-feature android:name="android.software.leanback" android:required="false"/>',
        '<uses-feature android:name="android.hardware.touchscreen" android:required="false"/>',
    ]
    app_attrs += ' android:banner="@mipmap/ic_launcher"'

lines = []
for p in perms:
    if p not in s:
        lines.append('<uses-permission android:name="%s"/>' % p)
lines += features
block = "\n    ".join(lines) + "\n\n    "

# atribut + izin sebelum <application
s = s.replace("<application", "<application" + app_attrs, 1)
s = s.replace("<application", block + "<application", 1)

# nama aplikasi
s = re.sub(r'android:label="[^"]*"', 'android:label="%s"' % label, s, count=1)

# supaya muncul di launcher Android TV
if role == "agent":
    s = re.sub(
        r'(<category android:name="android.intent.category.LAUNCHER"\s*/>)',
        r'\1\n                <category android:name="android.intent.category.LEANBACK_LAUNCHER"/>',
        s,
        count=1,
    )

open(path, "w", encoding="utf-8").write(s)
print("Manifest dipatch untuk", role)
