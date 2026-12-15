"""Build a portable Windows x64 client using the same Luau revision as the tests."""
from pathlib import Path
import hashlib
import posixpath
import re
import subprocess
import urllib.request
import zipfile
import shutil
import tempfile
import os

root = Path(__file__).resolve().parents[1]
os.chdir(root)
out = root / "build/native"
out.mkdir(parents=True, exist_ok=True)
version = "0.750"
luau = out / ("luau-" + version)
run = subprocess.check_call
if not luau.exists():
    archive = out / "luau.zip"
    urllib.request.urlretrieve("https://codeload.github.com/luau-lang/luau/zip/refs/tags/" + version, archive)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != "3fb6f74d8f5bbc9702ce4c7d858350c198b097bf312fbae556a706604f29b7ed":
        raise RuntimeError("Luau source checksum mismatch")
    with zipfile.ZipFile(archive) as z:
        z.extractall(out)

# Resolve literal module paths at build time. No filesystem/module loader in the game.
modules = {}
def include(path):
    if path in modules:
        return path
    modules[path] = None
    def resolve(match):
        dep = match[1]
        if dep.startswith("@game/ReplicatedStorage/Shared/"):
            dep = "src/shared/" + dep.split("Shared/", 1)[1]
        else:
            dep = posixpath.normpath(posixpath.join(posixpath.dirname(path), dep))
        return 'require("' + include(dep) + '")'
    source = Path(path + ".luau").read_text(encoding="utf-8-sig")
    modules[path] = re.sub(r'(?<![.\w])require\("([^"]+)"\)', resolve, source)
    return path

entry = include("desktop/game")
with (out/"bundle.luau").open("w",encoding="utf8") as f:
    f.write(Path("desktop/platform.luau").read_text(encoding="utf-8-sig"))
    for path, source in modules.items():
        f.write(f'\nloaders["{path}"]=function()\n{source}\nend\n')
    f.write(f'return require("{entry}")\n')

rc = out / "game.rc"
rc.touch()
run(["cmake","-S","desktop","-B",out,"-G","Visual Studio 17 2022","-A","x64"])
def build(target):
    run(["cmake","--build",out,"--config","Release","--target",target,"--parallel","6"])
compiler = out / "luau/Release/luau-compile.exe"
if not compiler.exists():
    build("luau/Luau.Compile.CLI")
with (out/"game.bin").open("wb") as f:
    run([compiler,"--binary","-O2","-g1",out/"bundle.luau"],stdout=f)
rc.write_text('101 RCDATA "'+(out/"game.bin").as_posix()+'"\n')
build("SlimeArena")
exe = out / "Release/SlimeArena.exe"
(out/'error.txt').unlink(missing_ok=True)
run([exe,"--test"],cwd=out,timeout=90)
package = root / "build/SlimeArena-Windows"
# The previous playtest may still be open. Package from the tested binary,
# and keep a runnable side-by-side copy when Windows locks the previous one.
files = [(exe,exe.name),(Path("desktop/Tester.txt"),"Readme.txt"),
         (luau/"LICENSE.txt","Luau-License.txt"),(luau/"lua_LICENSE.txt","Lua-License.txt")]
archive = package.with_suffix(".zip")
with zipfile.ZipFile(archive.with_suffix(".tmp"),"w",zipfile.ZIP_DEFLATED) as z:
    for src,name in files:
        z.write(src,name)
archive.with_suffix(".tmp").replace(archive)
package.mkdir(exist_ok=True)
try:
    shutil.copyfile(exe,package/exe.name)
except PermissionError:
    package=Path(tempfile.mkdtemp(prefix="SlimeArena-Windows-",dir=out.parent))
    shutil.copyfile(exe,package/exe.name)
for src,name in files[1:]:
    shutil.copyfile(src,package/name)
print("Playable",package/exe.name)
print("Verified",archive)
