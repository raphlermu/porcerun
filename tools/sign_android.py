import sys, re
p = sys.argv[1]
s = open(p).read()
if 'key.properties' not in s:
    s = "import java.util.Properties\nimport java.io.FileInputStream\n" + s
    block = '''android {
    signingConfigs {
        create("fixe") {
            val kp = Properties().apply { load(FileInputStream(rootProject.file("key.properties"))) }
            storeFile = file(kp.getProperty("storeFile"))
            storePassword = kp.getProperty("storePassword")
            keyAlias = kp.getProperty("keyAlias")
            keyPassword = kp.getProperty("keyPassword")
        }
    }'''
    s = re.sub(r'android\s*\{', lambda m: block, s, count=1)
    s = s.replace('signingConfig = signingConfigs.getByName("debug")', 'signingConfig = signingConfigs.getByName("fixe")')
open(p, 'w').write(s)
