#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Test the installation and two self-hosted generations.
set -eu

[ "$#" -eq 1 ] || { echo 'usage: test.sh distribution' >&2; exit 1; }
distribution=$(CDPATH= cd "$1" && pwd -P)
runner=$distribution/bin/amd64/aoe
tmp=$(mktemp -d "${TMPDIR:-/tmp}/aoe-test.XXXXXXXX")
trap 'rm -rf "$tmp"' 0
trap 'exit 1' HUP INT TERM
unset DISPLAY AOSPATH

fail() { echo "FAIL: $*" >&2; exit 1; }
for file in "$distribution"/obj/amd64/*; do
    case "$file" in
        *.Obj|*.Sym) ;;
        *) fail "unexpected installed module extension: ${file##*/}" ;;
    esac
done
run() {
    if ! timeout 300 "$@" > "$tmp/output" 2>&1; then
        cat "$tmp/output" >&2
        fail "$*"
    fi
}
reject() {
    if timeout 30 "$@" > "$tmp/output" 2>&1; then
        fail "unexpected success: $*"
    else
        status=$?
        [ "$status" -eq 1 ] || { cat "$tmp/output" >&2; fail "exit $status: $*"; }
    fi
}
contains() { grep -Fq -- "$1" "$tmp/output" || { cat "$tmp/output" >&2; fail "missing output: $1"; }; }

mkdir "$tmp/work"
cp "$distribution/examples/Hello.Mod" "$tmp/work/Hello.Mod"
cd "$tmp/work"
run "$runner" Compiler.Compile -p=Unix64 Hello.Mod
contains 'Hello done.'
[ -f obj/amd64/Hello.Obj ] && [ -f obj/amd64/Hello.Sym ] || fail 'missing compiled module'
[ ! -e Hello.Obj ] && [ ! -e Hello.Sym ] || fail 'default compiler output still uses current directory'
[ ! -e obj/amd64/Hello.GofUu ] && [ ! -e obj/amd64/Hello.SymUu ] || fail 'compiler still uses legacy extensions'
run "$runner" Hello.Run
contains 'Hello from an Active Oberon CLI object!'
if [ -L "$distribution/aoe" ]; then
    run "$distribution/aoe" Hello.Run
    contains 'Hello from an Active Oberon CLI object!'
fi
cat > UseHello.Mod <<'MODULE'
MODULE UseHello;
IMPORT Hello, Commands;
PROCEDURE Run*(context: Commands.Context);
BEGIN Hello.Run(context) END Run;
END UseHello.
MODULE
run "$runner" Compiler.Compile UseHello.Mod
run "$runner" UseHello.Run
contains 'Hello from an Active Oberon CLI object!'
run env PWD=/a/stale/working/directory "$runner" Hello.Run
contains 'Hello from an Active Oberon CLI object!'
printf 'Hello.Run\nexit\n' > "$tmp/input"
run "$runner" < "$tmp/input"
contains 'Hello from an Active Oberon CLI object!'
run "$runner" < /dev/null
printf '# a batch comment\nSystem.Show batch\nSystem.Ln\nHello.Run' > "$tmp/input"
run "$runner" < "$tmp/input"
contains batch
contains 'Hello from an Active Oberon CLI object!'
if grep -Fq '> ' "$tmp/output"; then fail 'batch mode prints interactive prompts'; fi
run "$runner" System
contains System.Show
run "$runner" System.ShowFile Hello.Mod
contains 'MODULE Hello;'
mkdir source
cp Hello.Mod source/Hello.Mod
run "$runner" System.ShowFile source/Hello.Mod
contains 'MODULE Hello;'
run "$runner" Compiler.Compile --destPath=./ Hello.Mod
[ -f Hello.Obj ] && [ -f Hello.Sym ] || fail 'explicit current-directory output failed'
run "$runner" Hello.Run
contains 'Hello from an Active Oberon CLI object!'
reject "$runner" MissingModule.Run
reject "$runner" --notAnOption
reject "$runner" compile Hello.Mod
reject "$runner" do 'System.Show old-alias'
reject "$runner" Compiler.Compile -p=NotAPlatform Hello.Mod
reject "$runner" Compiler.Compile --notAnOption Hello.Mod
printf 'MODULE Broken; BEGIN notDeclared := 1 END Broken.\n' > Broken.Mod
reject "$runner" Compiler.Compile Broken.Mod
reject "$runner" Compiler.Compile Missing.Mod
printf 'MissingModule.Run\nSystem.Show still-running\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
if grep -Fq still-running "$tmp/output"; then fail 'batch continues after a failed command'; fi
awk 'BEGIN { for (i=0;i<4100;i++) printf "x"; printf "\nSystem.Show should-not-run\n" }' > "$tmp/input"
reject "$runner" < "$tmp/input"
contains 'input line too long'
if grep -Fq should-not-run "$tmp/output"; then fail 'batch continued after an overlong line'; fi
run "$runner" System.DoCommands 'Compiler.Compile -p=Unix64 Hello.Mod~ Hello.Run~ System.ListModules~'
contains 'Hello from an Active Oberon CLI object!'
if grep -Eq 'XDisplay|WindowManager|WMGraphics|KbdMouse|DisplayRefresher' "$tmp/output"; then
    fail 'loaded a desktop module'
fi
echo 'PASS: compile, dynamic loading, active objects, shell, error status and no GUI modules'

# The future kernel-only backend must preserve active-object startup, monitor
# exclusion, AWAIT wakeups and live stack roots during collection.
run "$runner" Compiler.Compile "$distribution/tests/ActiveObjectContract.Mod"
for attempt in 1 2 3; do
    run timeout 30 "$runner" ActiveObjectContract.Run
    contains 'active object contract passed'
done
echo 'PASS: active objects, AWAIT, contention and live roots during collection'
run "$runner" Compiler.Compile "$distribution/tests/ActiveObjectGCRunning.Mod"
for attempt in 1 2 3; do
    run timeout 30 "$runner" ActiveObjectGCRunning.Run
    contains 'active object running GC passed'
done
echo 'PASS: active workers retain live roots during collection'

# Exercise the experimental amd64 syscall ABI through the existing runtime.
# This does not imply that the runner itself is independent of libc.
run "$runner" Compiler.Compile -p=Unix64 "$distribution/source/LinuxAMD64Syscalls.Mod"
cat > SyscallProbe.Mod <<'MODULE'
MODULE SyscallProbe;
IMPORT SYSTEM, LinuxAMD64Syscalls, Commands;
PROCEDURE Run*(context: Commands.Context);
VAR pid, fd, mapping: SIGNED64; data: ARRAY 2 OF CHAR; name: ARRAY 32 OF CHAR;
BEGIN
  pid := LinuxAMD64Syscalls.Call0(39); (* getpid *)
  ASSERT(pid > 0);
  ASSERT(LinuxAMD64Syscalls.Call3(3, -1, 0, 0) = -9); (* close: -EBADF *)
  name := "syscall-data";
  fd := LinuxAMD64Syscalls.Call6(257, -100, SYSTEM.VAL(SIGNED64, ADDRESS OF name), 0, 0, 0, 0); (* openat *)
  ASSERT(fd >= 0);
  ASSERT(LinuxAMD64Syscalls.Call3(0, fd, SYSTEM.VAL(SIGNED64, ADDRESS OF data), 1) = 1); (* read *)
  ASSERT(data[0] = 'a');
  (* mmap with a real fd and nonzero offset checks arguments four through six. *)
  mapping := LinuxAMD64Syscalls.Call6(9, 0, 4096, 1, 2, fd, 4096);
  ASSERT(mapping > 0);
  SYSTEM.GET(mapping, data[0]); ASSERT(data[0] = 'b');
  ASSERT(LinuxAMD64Syscalls.Call3(11, mapping, 4096, 0) = 0); (* munmap *)
  ASSERT(LinuxAMD64Syscalls.Call3(3, fd, 0, 0) = 0);
  context.out.String("raw syscalls passed"); context.out.Ln;
END Run;
END SyscallProbe.
MODULE
dd if=/dev/zero of=syscall-data bs=4096 count=2 2>/dev/null
printf a | dd of=syscall-data bs=1 seek=0 conv=notrunc 2>/dev/null
printf b | dd of=syscall-data bs=1 seek=4096 conv=notrunc 2>/dev/null
run "$runner" Compiler.Compile SyscallProbe.Mod
run "$runner" SyscallProbe.Run
contains 'raw syscalls passed'
echo 'PASS: experimental Linux amd64 syscall ABI, errors and six-argument mmap'

# Build from source in a fresh target directory, without hosted runtime objects.
mkdir -p "$tmp/static/kernel/amd64" "$tmp/static/source"
cp "$distribution"/kernel/amd64/*.Mod "$distribution/kernel/amd64/build.Tool" "$tmp/static/kernel/amd64/"
cp "$distribution/source/LinuxAMD64Syscalls.Mod" "$tmp/static/source/"
cp "$distribution/source/Linker.Mod" "$tmp/static/source/"
cp "$distribution/source/LinuxAMD64ELF.Mod" "$tmp/static/source/"
cp "$distribution/source/AMD64.Builtins.Mod" "$tmp/static/source/"
cp "$distribution/source/Streams.Mod" "$distribution/source/RealConversions.Mod" "$tmp/static/source/"
for mod in BitSets Strings StringPool ObjectFile Diagnostics GenericLinker; do
    cp "$distribution/source/$mod.Mod" "$tmp/static/source/"
done
cd "$tmp/static/kernel/amd64"
run "$runner" < build.Tool
run "$runner" < "$distribution/kernel/amd64/copy.Tool"
run env LC_ALL=C readelf -lW kernelcopy
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'kernelcopy needs dynamic loading'; fi
run sh -c 'cat "$1" | ./kernelcopy' sh "$runner"
cmp "$runner" "$tmp/output" || fail 'kernelcopy binary transfer'
cp "$runner" 'input with spaces'
run ./kernelcopy 'input with spaces' < /dev/null
cmp "$runner" "$tmp/output" || fail 'kernelcopy filename operand'
run ./kernelcopy - < 'input with spaces'
cmp "$runner" "$tmp/output" || fail 'kernelcopy explicit stdin'
reject ./kernelcopy no-such-input
contains 'cannot open input'
if timeout 15 ./kernelcopy 'input with spaces' extra > "$tmp/output" 2> usage; then fail 'kernelcopy accepted extra argument'
else [ "$?" -eq 2 ] || fail 'unexpected kernelcopy usage status'; fi
[ ! -s "$tmp/output" ] && grep -Fq 'usage: kernelcopy' usage || fail 'kernelcopy usage diagnostic'
run ./kernelcopy < /dev/null
[ ! -s "$tmp/output" ] || fail 'kernelcopy emitted bytes on EOF'
reject sh -c 'exec ./kernelcopy <&-'
reject sh -c 'exec ./kernelcopy >&-' < "$runner"
echo 'PASS: shipped compiler builds kernelcopy; binary pipe, EOF and I/O errors'
run "$runner" < "$distribution/kernel/amd64/wc.Tool"
run env LC_ALL=C readelf -lW kernelwc
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'kernelwc needs dynamic loading'; fi
run ./kernelwc < /dev/null
printf '0 0 0\n' > expected
cmp expected "$tmp/output" || fail 'kernelwc empty input'
# One word longer than the ring, mixed ASCII whitespace, and a final word
# containing NUL and a non-ASCII byte, without a terminating newline.
awk 'BEGIN {for (i=0; i<10000; i++) printf "x"}' > words
printf '\r\n\t\v\f hi\nA\000\377' >> words
run sh -c './kernelcopy words | ./kernelwc'
printf '2 3 10012\n' > expected
cmp expected "$tmp/output" || fail 'kernelwc streaming counts'
reject sh -c 'exec ./kernelwc <&- > counts'
contains 'kernelwc: input failed'
[ ! -s counts ] || fail 'kernelwc reported counts on input failure'
reject sh -c 'exec ./kernelwc >&-' < words
echo 'PASS: standalone kernelwc, cross-buffer words, binary bytes and failed I/O'
run "$runner" < "$distribution/kernel/amd64/cli.Tool"
run env LC_ALL=C readelf -lW kernelcli
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'kernelcli needs dynamic loading'; fi
run ./kernelcli --help
contains 'KernelCopy.Run'; contains 'KernelWC.Run'
# Run with only the CLI binary available: dispatch must not need the
# standalone commands, a shell, a module directory, or a populated PATH.
mkdir "$tmp/cli-only"
cp kernelcli "$tmp/cli-only/"
cd "$tmp/cli-only"
# Inspect declared dependencies from the object alone. KernelStreamCopy.Sym
# describes the source interface; generated monitor/activation hooks are
# resolved separately via section fixups, not inferred from this list.
cp "$tmp/static/kernel/amd64/obj/amd64/KernelStreamCopy.Obj" worker.Obj
run ./kernelcli KernelObjects.Inspect < worker.Obj
printf 'offers KernelStreamCopy\nrequires KernelIO\n' > expected-header
cmp expected-header "$tmp/output" || fail 'freestanding object header import list'
run ./kernelcli KernelObjects.Inspect --sections < "$tmp/static/kernel/amd64/obj/amd64/KernelCopy.Obj"
grep -Eq '^references 0x[0-9a-f]{16} KernelInstances\.Activate$' "$tmp/output" || fail 'missing generated activation reference'
run ./kernelcli KernelObjects.Inspect --sections < "$tmp/static/kernel/amd64/obj/amd64/KernelInstances.Obj"
grep -Eq '^alias 0x[0-9a-f]{16} KernelInstances\.Activate$' "$tmp/output" || fail 'missing activation definition'
# Two byte section, one sparse segment. Exercise signed 64-bit fingerprint
# extrema and reject data extending beyond the declared size.
printf 'FoxOFB v8.S\000\000\001\001\177\000\001\004\001\177' > prefix
for fp in 8000000000000000 7fffffffffffffff; do
    cp prefix section
    if [ "$fp" = 8000000000000000 ]; then printf '\200\200\200\200\200\200\200\200\200\177' >> section
    else printf '\377\377\377\377\377\377\377\377\377\000' >> section; fi
    printf '\010\000\001\000\000\002\002\000xy\000' >> section
    run ./kernelcli KernelObjects.Inspect --sections < section
    contains "section 0x$fp S"
done
cp prefix section
printf '\000\010\000\001\000\000\002\002\001xy\000' >> section
reject ./kernelcli KernelObjects.Inspect --sections < section
contains 'cannot inspect FoxOFB v8 sections'
run ./kernelcli KernelObjects.Inspect < "$distribution/obj/amd64/FoxIntermediateBackend.Obj"
contains 'offers FoxIntermediateBackend'; contains 'requires FoxSections'
for bad in 'FoxOFB v7.' 'FoxOFT v8.' 'FoxOFB v8.unterminated' \
    'FoxOFB v8.M\000\000\001\002\177\000' 'FoxOFB v8.M\000\000\001\201'; do
    printf '%b' "$bad" > invalid-header
    reject ./kernelcli KernelObjects.Inspect < invalid-header
    contains 'cannot read binary FoxOFB v8 header'
done
echo 'PASS: freestanding FoxOFB v8 header inspection, binary-only and malformed inputs'
mkdir -p "$tmp/symbol-check/build" "$tmp/symbol-check/incompatible"
cd "$tmp/symbol-check/build"
cat > Measure.Mod <<'MODULE'
MODULE Measure;
VAR previous: SIGNED32;
PROCEDURE Value*(x: SIGNED32): SIGNED32;
BEGIN previous := x; RETURN previous+1 END Value;
END Measure.
MODULE
cat > MeasureClient.Mod <<'MODULE'
MODULE MeasureClient;
IMPORT Measure;
PROCEDURE Run*(): SIGNED32;
BEGIN RETURN Measure.Value(41) END Run;
END MeasureClient.
MODULE
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple Measure.Mod
cp obj/amd64/Measure.Obj "$tmp/cli-only/untagged.Obj"
run "$runner" Compiler.Compile -p=KernelAMD64 Measure.Mod
run "$runner" Compiler.Compile -p=KernelAMD64 MeasureClient.Mod
cp obj/amd64/*.Obj "$tmp/cli-only/"
# Independent oracle: data references in Measure and the call from the
# separately compiled client must produce the same bytes as the raw linker.
run "$runner" Linker.Link -p=Linux64 --useAll --path=obj/amd64/ --fileName=reference.bin Measure MeasureClient
cd "$tmp/symbol-check/incompatible"
sed 's/SIGNED32/SIGNED64/g' ../build/Measure.Mod > Measure.Mod
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple Measure.Mod
cp obj/amd64/Measure.Obj "$tmp/cli-only/other library.Obj"
cd "$tmp/cli-only"
run ./kernelcli KernelObjects.Check MeasureClient.Obj Measure.Obj
run ./kernelcli KernelObjects.Relocate Measure.Obj MeasureClient.Obj
[ -s "$tmp/output" ] || fail 'empty relocated image'
cmp "$tmp/symbol-check/build/reference.bin" "$tmp/output" || fail 'relocated objects differ from raw linker'
run ./kernelcli KernelObjects.Relocate MeasureClient.Obj Measure.Obj
[ -s "$tmp/output" ] || fail 'empty forward-reference image'
reject sh -c 'exec ./kernelcli KernelObjects.Relocate MeasureClient.Obj > partial.bin'
contains 'unresolved: Measure.Value'
[ ! -s partial.bin ] || fail 'partial image written on relocation failure'
# A one-byte PC-relative self-reference (S = P). The signed addend must
# fit the patch field; a zero-length ABI marker follows it in the layout.
printf 'FoxOFB v8.S\000@KernelABI\000linux-amd64-v1\000\000\001\001\177\000' > tagged-header
printf '\001\006\001\002\003\177\000\010\000\001\000\000\000\000' >> tagged-header
printf '\001\004\001\177\000\010\000\001\000\001\001\001\177\000\001\000\001\000\010\001' >> tagged-header
cp tagged-header rel8.Obj
printf '\200\177\000\000' >> rel8.Obj
run ./kernelcli KernelObjects.Relocate rel8.Obj
printf '\200' > expected-rel8
cmp expected-rel8 "$tmp/output" || fail 'negative rel8 boundary'
cp tagged-header rel8.Obj
printf '\200\001\000\000' >> rel8.Obj
reject sh -c 'exec ./kernelcli KernelObjects.Relocate rel8.Obj > partial.bin'
contains 'relocation out of range'
[ ! -s partial.bin ] || fail 'overflowing relocation wrote bytes'
echo 'PASS: applying kernel object relocations, raw linker parity and patch range checks'
mkdir "$tmp/plugin"; cd "$tmp/plugin"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/plugin/Measure.Mod"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/plugin/KernelPlugin.Mod"
plugincli="$tmp/cli-only/kernelcli"
if timeout 15 "$plugincli" KernelObjects.Run obj/amd64/KernelPlugin.Obj obj/amd64/Measure.Obj; then fail 'expected plugin status 42'
else [ "$?" -eq 42 ] || fail 'wrong plugin result or failed dynamic call'; fi
mkdir 'module dir'
cp obj/amd64/KernelPlugin.Obj 'module dir/'
reject "$plugincli" KernelObjects.Run 'module dir/KernelPlugin.Obj'
contains 'cannot open imported module'; contains 'Measure'
cp obj/amd64/KernelPlugin.Obj 'module dir/Measure.Obj'
reject "$plugincli" KernelObjects.Run 'module dir/KernelPlugin.Obj'
contains 'object does not offer the requested module'; contains 'Measure'
# Both the entry and its direct dependency import Measure. Read it once,
# and discover an additional transitive import not named by the entry.
cat > Step.Mod <<'MODULE'
MODULE Step;
IMPORT Measure;
VAR base: SIGNED32;
PROCEDURE Base*(): SIGNED32;
BEGIN RETURN base END Base;
BEGIN base := Measure.Value(20) END Step.
MODULE
cat > Helper.Mod <<'MODULE'
MODULE Helper;
IMPORT Measure, Step;
VAR cached: SIGNED32;
PROCEDURE Compute*(): SIGNED32;
BEGIN RETURN cached END Compute;
BEGIN cached := Measure.Value(Step.Base()) END Helper.
MODULE
cat > KernelPlugin.Mod <<'MODULE'
MODULE KernelPlugin;
IMPORT Measure, Helper;
VAR result: SIGNED32;
PROCEDURE Run*(): SIGNED32;
BEGIN RETURN result END Run;
BEGIN result := Measure.Value(19) + Helper.Compute() END KernelPlugin.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 Step.Mod
run "$runner" Compiler.Compile -p=KernelAMD64 Helper.Mod
run "$runner" Compiler.Compile -p=KernelAMD64 KernelPlugin.Mod
cp obj/amd64/*.Obj 'module dir/'
if timeout 15 "$plugincli" KernelObjects.Run 'module dir/KernelPlugin.Obj'; then fail 'expected discovered plugin status 42'
else [ "$?" -eq 42 ] || fail 'transitive or repeated binary-only import failed'; fi
if timeout 15 "$plugincli" KernelObjects.Run obj/amd64/Step.Obj obj/amd64/KernelPlugin.Obj obj/amd64/Measure.Obj obj/amd64/Helper.Obj; then fail 'expected explicit plugin status 42'
else [ "$?" -eq 42 ] || fail 'dependency-first initialization of explicit object list failed'; fi
# A tagged empty module with a self import. Even an extra explicit module
# is checked for cycles before any body is called.
printf 'FoxOFB v8.Loop\000@KernelABI\000linux-amd64-v1\000\000\001\001\177\001\001\177\001\006\001\002\003\177\000\010\000\001\000\000\000\000' > Loop.Obj
reject "$plugincli" KernelObjects.Run obj/amd64/KernelPlugin.Obj obj/amd64/Measure.Obj obj/amd64/Step.Obj obj/amd64/Helper.Obj Loop.Obj
contains 'cyclic module imports'
reject "$plugincli" KernelObjects.Run obj/amd64/Measure.Obj
contains 'expected exported KernelPlugin.Run'
cat > KernelPlugin.Mod <<'MODULE'
MODULE KernelPlugin;
PROCEDURE Run*(argument: SIGNED32): SIGNED32;
BEGIN RETURN argument END Run;
END KernelPlugin.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 KernelPlugin.Mod
reject "$plugincli" KernelObjects.Run obj/amd64/KernelPlugin.Obj
contains 'expected exported KernelPlugin.Run'
cd "$tmp/cli-only"
echo 'PASS: invoking a separately compiled kernel plugin and checking its entry signature'
mkdir -p "$tmp/resident/obj/amd64" "$tmp/resident/run"
cd "$tmp/resident"
kernelobj="$tmp/static/kernel/amd64/obj/amd64"
cp "$kernelobj/KernelIO.Sym" "$kernelobj/LinuxAMD64Syscalls.Sym" obj/amd64/
cp "$kernelobj/KernelArguments.Sym" "$kernelobj/Builtins.Sym" obj/amd64/
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/BuiltinStringProbe.Mod"
mkdir -p builtins-only/obj/amd64
cp obj/amd64/BuiltinStringProbe.Obj builtins-only/obj/amd64/
(
    cd builtins-only
    run "$plugincli" KernelObjects.Inspect --sections < obj/amd64/BuiltinStringProbe.Obj
    contains 'Builtins.CompareString'; contains 'Builtins.CopyString'
    if grep -Fq 'requires Builtins' "$tmp/output"; then fail 'fixture did not exercise implicit Builtins fixups'; fi
    run "$plugincli" BuiltinStringProbe.Check
    reject "$plugincli" KernelObjects.Check --kernel-abi obj/amd64/BuiltinStringProbe.Obj
    contains 'unresolved: Builtins.'
)
echo 'PASS: resolving Fox-generated string operations to the resident A2 Builtins'
cp "$kernelobj/Heaps.Sym" "$kernelobj/KernelMutexes.Sym" "$kernelobj/KernelFutexes.Sym" obj/amd64/
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapArrayProbe.Mod"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapRecordProbe.Mod"
(
    cd builtins-only
    cp ../obj/amd64/HeapArrayProbe.Obj ../obj/amd64/HeapRecordProbe.Obj obj/amd64/
    run "$plugincli" KernelObjects.Inspect --sections < obj/amd64/HeapArrayProbe.Obj
    contains 'Heaps.NewArray'
    contains 'Heaps.NewSys'
    run "$plugincli" HeapArrayProbe.Check extra
    run "$plugincli" KernelObjects.Inspect --sections < obj/amd64/HeapRecordProbe.Obj
    contains 'Heaps.NewRec'
    contains 'Heaps.NewArray'
    contains 'Heaps.CopyRecord'
    contains 'Heaps.CopyArray'
    run "$plugincli" HeapRecordProbe.Check
)
echo 'PASS: loaded commands allocating raw storage, arrays and extensible records'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/plugin/hello/KernelPlugin.Mod"
cp obj/amd64/KernelPlugin.Obj run/
run "$plugincli" KernelObjects.Run run/KernelPlugin.Obj
printf 'Hello from a loaded module!\n' > expected
cmp expected "$tmp/output" || fail 'plugin output through resident KernelIO'
reject "$plugincli" KernelObjects.Check --kernel-abi run/KernelPlugin.Obj
contains 'unresolved: KernelIO.WriteLine'
reject "$plugincli" KernelObjects.Run run/KernelPlugin.Obj "$kernelobj/KernelIO.Obj"
contains 'cannot replace resident module'
# This dependency would print during initialization. Its valid reference must
# not mask an incompatible reference to the same export in another module.
cat > Probe.Mod <<'MODULE'
MODULE Probe;
IMPORT KernelIO;
VAR status*: SIGNED64;
BEGIN status := KernelIO.WriteLine(1,"probe initialized") END Probe.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 Probe.Mod
cat > KernelIO.Mod <<'MODULE'
MODULE KernelIO;
PROCEDURE WriteLine*(fd: SIGNED64; CONST message: ARRAY OF CHAR): SIGNED64;
BEGIN RETURN fd END WriteLine;
END KernelIO.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 KernelIO.Mod
cat > KernelPlugin.Mod <<'MODULE'
MODULE KernelPlugin;
IMPORT Probe, KernelIO;
PROCEDURE Run*(): SIGNED32;
BEGIN RETURN SIGNED32(Probe.status + KernelIO.WriteLine(1,"wrong signature")) END Run;
END KernelPlugin.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 KernelPlugin.Mod
reject "$plugincli" KernelObjects.Run obj/amd64/Probe.Obj obj/amd64/KernelPlugin.Obj
contains 'runtime fingerprint mismatch: KernelIO.WriteLine'
if grep -Fq 'probe initialized' "$tmp/output"; then fail 'called initializer before validating runtime references'; fi
cp "$kernelobj/KernelIO.Sym" obj/amd64/
cat > KernelPlugin.Mod <<'MODULE'
MODULE KernelPlugin;
IMPORT KernelIO;
PROCEDURE Run*(): SIGNED32;
BEGIN KernelIO.ErrorLine("not exported"); RETURN 0 END Run;
END KernelPlugin.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 KernelPlugin.Mod
reject "$plugincli" KernelObjects.Run obj/amd64/KernelPlugin.Obj
contains 'unknown runtime export: KernelIO.ErrorLine'
echo 'PASS: calling resident KernelIO from a binary-only plugin and rejecting incompatible runtime imports'
cp "$kernelobj/KernelArguments.Sym" obj/amd64/
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/commands/Echo.Mod"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/plugin/echo/KernelPlugin.Mod"
cp obj/amd64/KernelPlugin.Obj obj/amd64/Echo.Obj run/
printf '%s\n' 'two words' '' '--' 'missing.Obj' > expected
run "$plugincli" KernelObjects.Run run/KernelPlugin.Obj -- 'two words' '' -- missing.Obj
cmp expected "$tmp/output" || fail 'loaded command lost argv boundaries'
run "$plugincli" -c "KernelObjects.Run run/KernelPlugin.Obj -- 'two words' '' -- missing.Obj"
cmp expected "$tmp/output" || fail 'loaded command lost parsed word boundaries'
run "$plugincli" KernelObjects.Run run/KernelPlugin.Obj --
[ ! -s "$tmp/output" ] || fail 'loaded command received extra operands'
long=$(awk 'BEGIN { for(i=0;i<601;i++) printf "x" }')
printf '%s\n' "$long" > expected
run "$plugincli" KernelObjects.Run run/KernelPlugin.Obj -- "$long"
cmp expected "$tmp/output" || fail 'loaded echo truncated an operand'
reject "$plugincli" KernelObjects.Run run/KernelPlugin.Obj
contains 'expected exported KernelPlugin.Run'
cat > KernelPlugin.Mod <<'MODULE'
MODULE KernelPlugin;
IMPORT KernelIO;
VAR status: SIGNED64;
PROCEDURE Command*(count: SIGNED64): SIGNED32;
BEGIN RETURN SIGNED32(count) END Command;
BEGIN status := KernelIO.WriteLine(1,"bad command initialized") END KernelPlugin.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 KernelPlugin.Mod
reject "$plugincli" KernelObjects.Run obj/amd64/KernelPlugin.Obj --
contains 'expected exported KernelPlugin.Command'
if grep -Fq 'bad command initialized' "$tmp/output"; then fail 'called initializer before validating command signature'; fi
echo 'PASS: passing borrowed operands to typed kernel commands through argv and -c'
mkdir -p named/obj/amd64
cp obj/amd64/Echo.Obj named/obj/amd64/
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/commands/PlainEcho.Mod"
cp obj/amd64/PlainEcho.Obj named/obj/amd64/
cp "$kernelobj/POLPO-Texts.Sym" obj/amd64/
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/TextArgsProbe.Mod"
cp "$kernelobj/POLPO-Texts.Obj" obj/amd64/TextArgsProbe.Obj named/obj/amd64/
# This fixture stands in for an independent, unqualified Texts provider.
cat > Texts.Mod <<'MODULE'
MODULE Texts;
PROCEDURE Version*(): SIGNED32;
BEGIN RETURN 42 END Version;
END Texts.
MODULE
cat > TextNamespaceProbe.Mod <<'MODULE'
MODULE TextNamespaceProbe;
IMPORT Native := Texts, Texts IN POLPO, Args := KernelArguments;
PROCEDURE Check*(CONST args: Args.List): SIGNED32;
VAR r: Texts.Reader; word: ARRAY 16 OF CHAR;
BEGIN
	Texts.OpenArgs(r);
	IF (Native.Version() # 42) OR ~Texts.Arg(r,word) OR (word[0] # 'p') THEN RETURN 1 END;
	RETURN 0
END Check;
END TextNamespaceProbe.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 Texts.Mod TextNamespaceProbe.Mod
cp obj/amd64/Texts.Obj obj/amd64/TextNamespaceProbe.Obj named/obj/amd64/
cat > Words.Mod <<'MODULE'
MODULE Words;
IMPORT Args := KernelArguments, Echo, KernelIO;
VAR status: SIGNED64;
PROCEDURE Print*(CONST words: Args.List): SIGNED32;
BEGIN
  IF (Args.CurrentItem(0) # Args.Item(words,0)) OR (Args.CurrentItem(words.count) # 0) THEN RETURN 1 END;
  RETURN Echo.Run(words)
END Print;
PROCEDURE Count*(CONST words: Args.List): SIGNED32;
BEGIN RETURN SIGNED32(words.count) END Count;
PROCEDURE Other*(): SIGNED32;
BEGIN RETURN 0 END Other;
PROCEDURE Ping*;
BEGIN status := KernelIO.WriteLine(1,"pong") END Ping;
PROCEDURE Scalar*(n: SIGNED32);
BEGIN status := n END Scalar;
BEGIN
  IF Args.CurrentItem(0) = 0 THEN status := KernelIO.WriteLine(2,"Words initialized")
  ELSE status := KernelIO.WriteLine(2,"initializer saw command operands") END
END Words.
MODULE
run "$runner" Compiler.Compile -p=KernelAMD64 Words.Mod
cp obj/amd64/Words.Obj named/obj/amd64/
cd named
mkdir "$tmp/hosted-prompt"
cat > "$tmp/hosted-prompt/Words.Mod" <<'MODULE'
MODULE Words;
IMPORT Commands;
PROCEDURE Print*(c: Commands.Context);
VAR word: ARRAY 128 OF CHAR;
BEGIN IF c.arg.GetString(word) THEN c.out.String(word); c.out.Ln END END Print;
PROCEDURE Count*(c: Commands.Context);
BEGIN END Count;
END Words.
MODULE
(cd "$tmp/hosted-prompt" && run "$runner" Compiler.Compile -p=Unix64 Words.Mod)
for work in "$tmp/hosted-prompt" "$PWD"; do
    mkdir "$work/nav-target"
    touch "$work/nav-target/unique file" "$work/nav-target/.unlisted"
    ln -s nav-target "$work/nav-link dir"
done
run python3 "$distribution/tests/prompt.py" "$runner" "$tmp/hosted-prompt"
run python3 "$distribution/tests/prompt.py" "$plugincli" "$PWD"
printf 'Echo.Run "two words"\nEcho.Run second\n' > batch
run "$plugincli" < batch
printf 'two words\nsecond\n' > expected
cmp expected "$tmp/output" || fail 'prompt or word splitting in kernel batch mode'
echo 'PASS: hosted and kernel prompts handling the same completion and editing keystrokes'
cat > 'inner script.Tool' <<'SCRIPT'
# A sourced script shares the caller's alias table and job list.
alias greet='Echo.Run "two words"'
alias chain=greet middle
chain '' tail | KernelCopy.Run > sourced-output &
exit
Echo.Run never-written
SCRIPT
cat > outer.Tool <<'SCRIPT'
Shell.Source "inner script.Tool"
wait
KernelCopy.Run sourced-output
chain final
alias
unalias greet chain
alias
SCRIPT
run "$plugincli" Shell.Source outer.Tool
printf '%s\n' 'two words' middle '' tail 'two words' middle final \
    'alias chain=greet middle' 'alias greet=Echo.Run "two words"' > expected
cmp expected "$tmp/output" || fail 'nested source or alias expansion changed arguments or session state'
printf 'Shell.Source "inner script.Tool"\r\nwait\nalias gone=Echo.Run\nalias gone  \nalias\nchain end' > batch
run "$plugincli" < batch
printf '%s\n' 'alias chain=greet middle' 'alias greet=Echo.Run "two words"' 'two words' middle end > expected
cmp expected "$tmp/output" || fail 'batch alias removal, line endings or sourcing'
printf '%s\n' 'alias a=b' 'alias b=a' 'a > untouched' > cycle.Tool
reject_code=0
timeout 15 "$plugincli" Shell.Source cycle.Tool > "$tmp/output" 2>&1 || reject_code=$?
[ "$reject_code" -eq 2 ] || fail 'failed to reject alias cycle'
contains 'alias expansion cycle'
[ ! -e untouched ] || fail 'alias cycle created redirected output'
printf '%s\n' 'Shell.Source recursive.Tool' > recursive.Tool
reject_code=0
timeout 15 "$plugincli" -c 'source recursive.Tool' > "$tmp/output" 2>&1 || reject_code=$?
[ "$reject_code" -eq 2 ] || fail 'failed to reject recursive source'
contains 'script nesting limit exceeded'
reject "$plugincli" Shell.Source absent.Tool
contains 'cannot open script'
printf '%s\n' 'KernelCopy.Run' > consume.Tool
printf 'data from stdin\n' > input-data
run "$plugincli" Shell.Source consume.Tool < input-data
cmp input-data "$tmp/output" || fail 'script and command stdin were not independent'
echo 'PASS: expanding aliases and sourcing scripts in the kernel shell session'
printf '%s\n' '# legacy alias file' 'hello=Echo.Run "default alias"' > Shell.Alias
run "$plugincli" hello extra
printf '%s\n' 'default alias' extra > expected
cmp expected "$tmp/output" || fail 'default alias file was not loaded before argv dispatch'
cat > 'startup config.Tool' <<'SCRIPT'
alias hello='Echo.Run "configured alias"'
savealias "saved aliases.Tool"
alias other=Echo.Run added
savealias
SCRIPT
run "$plugincli" '--config="startup config.Tool"' hello 'two operands' ''
printf '%s\n' 'configured alias' 'two operands' '' > expected
cmp expected "$tmp/output" || fail 'config did not preserve argv boundaries or alias state'
grep -Fxq 'alias other=Echo.Run added' 'saved aliases.Tool' || fail 'savealias forgot its last path'
printf '%s\n' 'loadalias "saved aliases.Tool"' > load.Tool
run "$plugincli" --config load.Tool -c 'other extra'
printf '%s\n' added extra > expected
cmp expected "$tmp/output" || fail 'saved alias did not load before -c'
printf '%s\n' 'loadalias missing-alias-file' > bad-config.Tool
reject "$plugincli" --config=bad-config.Tool hello
contains 'cannot open alias file'
if grep -Fq 'default alias' "$tmp/output"; then fail 'ran requested command after config failure'; fi
rm Shell.Alias
echo 'PASS: alias persistence and startup scripts in the kernel shell'
cat > 'nested batch.Tool' <<'SCRIPT'
alias nested=Echo.Run from-nested
nested first
exit
Echo.Run never-written
SCRIPT
printf '%s\n' 'batch < "nested batch.Tool" > "nested result"' 'nested second' > batch
run "$plugincli" < batch
printf '%s\n' from-nested second > expected
cmp expected "$tmp/output" || fail 'nested exit or descriptor restoration'
printf '%s\n' from-nested first > expected
cmp expected 'nested result' || fail 'nested batch did not redirect output'
printf '%s\n' 'nested from-stdin' 'exit' > batch
run "$plugincli" Shell.RunFile 'nested batch.Tool' < batch
printf '%s\n' from-nested first from-nested from-stdin > expected
cmp expected "$tmp/output" || fail 'Shell.RunFile did not carry script aliases into its shell'
printf '%s\n' 'Shell.Start < loop-batch.Tool' > loop-batch.Tool
reject_code=0
timeout 15 "$plugincli" Shell.Source loop-batch.Tool > "$tmp/output" 2>&1 || reject_code=$?
[ "$reject_code" -eq 2 ] || fail 'failed to reject recursive Shell.Start'
contains 'shell nesting limit exceeded'
echo 'PASS: nested kernel shell, shared aliases and scoped redirections'
run "$plugincli" -c "Echo.Run 'two words' '' -- --kernel-abi"
printf '%s\n' 'two words' '' -- --kernel-abi > expected
cmp expected "$tmp/output" || fail 'named command lost parsed operands'
run "$plugincli" Words.Print --kernel-abi
printf '%s\n' 'Words initialized' --kernel-abi > expected
cmp expected "$tmp/output" || fail 'named command discovery, initialization or operand forwarding failed'
if timeout 15 "$plugincli" Words.Count one two three; then fail 'expected operand count'; else [ "$?" -eq 3 ] || fail 'named command returned wrong status'; fi
if timeout 15 "$plugincli" -c 'Words.Count one two three | Words.Count one two'; then fail 'expected pipeline failure'
else [ "$?" -eq 3 ] || fail 'pipeline did not return the leftmost failed status'; fi
printf '%s\n' 'Words.Count one two three | Words.Count one &' 'Words.Count one two &' 'Shell.Wait' > batch
if timeout 15 "$plugincli" < batch > "$tmp/output" 2>&1; then fail 'wait lost a failed background status'
else [ "$?" -eq 3 ] || fail 'wait did not return the first failed job and stage'; fi
run "$plugincli" Words.Ping
printf '%s\n' 'Words initialized' pong > expected
cmp expected "$tmp/output" || fail 'parameterless command dispatch or result'
run "$plugincli" -c 'Words.Ping | Shell.Copy > plain-command-output'
printf 'pong\n' > expected
cmp expected plain-command-output || fail 'parameterless command in a pipeline'
printf '%s\n' 'two words' '' -- --kernel-abi > expected
run "$plugincli" PlainEcho.Run 'two words' '' -- --kernel-abi
cmp expected "$tmp/output" || fail 'implicit argument view lost argv boundaries'
run "$plugincli" -c "PlainEcho.Run 'two words' '' -- --kernel-abi | Shell.Copy"
cmp expected "$tmp/output" || fail 'implicit argument view lost pipeline operand boundaries'
run "$plugincli" PlainEcho.Run
[ ! -s "$tmp/output" ] || fail 'implicit argument view included runner arguments with no operands'
rm obj/amd64/PlainEcho.Obj
echo 'PASS: borrowing current operands in parameterless commands without exposing them to initializers'
printf '%s\n' 'two words' '' '~' 'x|y' 'last' > expected
run "$plugincli" TextArgsProbe.Print 'two words' '' '~' 'x|y' last
cmp expected "$tmp/output" || fail 'Texts.Arg did not preserve argv boundaries'
run "$plugincli" -c "TextArgsProbe.Print 'two words' '' '~' 'x|y' last | Shell.Copy"
cmp expected "$tmp/output" || fail 'Texts.Arg reparsed decoded shell words'
run "$plugincli" TextArgsProbe.Print
[ ! -s "$tmp/output" ] || fail 'Texts.Arg exposed runner argv instead of operands'
run "$plugincli" TextArgsProbe.Check fit long ''
run "$plugincli" TextNamespaceProbe.Check polpo
mv obj/amd64/POLPO-Texts.Obj saved-polpo.Obj
reject "$plugincli" TextNamespaceProbe.Check polpo
contains 'cannot open imported module:'; contains 'POLPO-Texts'
mv saved-polpo.Obj obj/amd64/POLPO-Texts.Obj
rm obj/amd64/TextArgsProbe.Obj obj/amd64/TextNamespaceProbe.Obj obj/amd64/Texts.Obj obj/amd64/POLPO-Texts.Obj
echo 'PASS: reading operands through namespaced polpo Texts alongside an unqualified Texts module'
for entry in Words.Other Words.Scalar Words.Missing; do
    reject "$plugincli" "$entry"; contains 'expected exported command'
    if grep -Fq 'Words initialized' "$tmp/output"; then fail 'called initializer before validating named entry'; fi
done
cp obj/amd64/Words.Obj obj/amd64/Imposter.Obj
reject "$plugincli" Imposter.Print
contains 'command object does not offer requested module'
for bad in '../Echo.Run' Echo..Run .Run Echo. "$(awk 'BEGIN { for (i=0;i<128;i++) printf "x" }').Run"; do
    if timeout 15 "$plugincli" "$bad" > "$tmp/output" 2>&1; then fail 'accepted invalid command name'
    else [ "$?" -eq 2 ] || fail 'unexpected invalid-name status'; fi
    contains 'expected Module.Procedure'
done
echo 'PASS: selecting named commands from trusted amd64 objects before initialization'
rm obj/amd64/Echo.Obj   # Words imports Echo; discovery reads only Words.Obj.
run "$plugincli" -c 'Words'
LC_ALL=C sort "$tmp/output" > listed
printf '%s\n' Words.Count Words.Ping Words.Print > expected
cmp expected listed || fail 'listing ran an initializer or included a non-command'
reject "$plugincli" Imposter
contains 'cannot read command list for requested module'
printf '\001' >> obj/amd64/Words.Obj   # truncated final section, after both entries
reject sh -c 'exec "$1" Words > listed' sh "$plugincli"
[ ! -s listed ] || fail 'listing printed a partial result for malformed input'
LC_ALL=C sed 's/linux-amd64-v1/linux-amd64-v2/g' ../obj/amd64/Words.Obj > obj/amd64/Words.Obj
reject sh -c 'exec "$1" Words > listed' sh "$plugincli"
contains 'incompatible kernel ABI marker'
[ ! -s listed ] || fail 'listed commands from an incompatible ABI'
echo 'PASS: listing typed and parameterless commands without initializer side effects'
mkfifo obj/amd64/Pipe.Obj
mkdir obj/amd64/Dir.Obj
ln -s ../absent obj/amd64/Link.Obj
i=0; while [ "$i" -lt 180 ]; do : > "obj/amd64/Extra$i.Sym"; i=$((i+1)); done
run "$plugincli" --modules
[ ! -s "$tmp/output" ] || fail 'module scan advertised incompatible objects or unrelated entries'
cp ../obj/amd64/Words.Obj obj/amd64/
run "$plugincli" --modules
printf 'Words\n' > expected
cmp expected "$tmp/output" || fail 'module scan required an import or ran an initializer'
cp ../obj/amd64/Echo.Obj "$kernelobj/KernelIO.Obj" obj/amd64/
run "$plugincli" -c '--modules'
printf 'Echo\nWords\n' > expected
cmp expected "$tmp/output" || fail 'module scan lost directory entries, order or signature filtering'
echo 'PASS: discovering command modules across directory batches from object metadata'
(
    mkdir -p 'kernel install/bin/amd64' 'kernel install/obj/amd64' 'outside project/obj/amd64'
    cp "$plugincli" 'kernel install/bin/amd64/kernelcli'
    cp ../obj/amd64/Words.Obj ../obj/amd64/Echo.Obj 'kernel install/obj/amd64/'
    mv 'kernel install' 'moved kernel install'
    ln -s '../moved kernel install/bin/amd64/kernelcli' 'outside project/via-link'
    cd 'outside project'
    run ./via-link --modules
    printf '%s\n' Echo Words > expected
    cmp expected "$tmp/output" || fail 'relocated kernel installation module listing'
    run ./via-link Echo
    contains 'Echo.Run'
    run ./via-link Words.Print installed
    contains 'Words initialized'; contains 'installed'
    cat > Echo.Mod <<'MODULE'
MODULE Echo;
IMPORT Args := KernelArguments, KernelIO;
PROCEDURE Run*(CONST args: Args.List): SIGNED32;
BEGIN IF KernelIO.WriteLine(1,"project override") # 0 THEN RETURN 1 END; RETURN 0 END Run;
END Echo.
MODULE
    cp "$kernelobj/KernelArguments.Sym" "$kernelobj/KernelIO.Sym" "$kernelobj/LinuxAMD64Syscalls.Sym" obj/amd64/
    run "$runner" Compiler.Compile -p=KernelAMD64 Echo.Mod
    run ./via-link Words.Print
    contains 'project override'
    printf 'not an object\n' > obj/amd64/Echo.Obj
    reject ./via-link Echo.Run
    contains 'object check failed'
    run ./via-link --modules
    printf 'Words\n' > expected
    cmp expected "$tmp/output" || fail 'installed discovery did not respect local object shadowing'
)
echo 'PASS: relocatable kernel module lookup through symlinks, with project overrides'
cd "$tmp/cli-only"
run ./kernelcli KernelObjects.Check --kernel-abi MeasureClient.Obj Measure.Obj
run ./kernelcli KernelObjects.Check MeasureClient.Obj untagged.Obj
reject ./kernelcli KernelObjects.Check --kernel-abi MeasureClient.Obj untagged.Obj
contains 'missing kernel ABI marker'
reject ./kernelcli KernelObjects.Check --kernel-abi "$distribution/obj/amd64/Shell.Obj"
contains 'missing kernel ABI marker'
LC_ALL=C sed 's/linux-amd64-v1/linux-amd64-v2/g' Measure.Obj > newer.Obj
reject ./kernelcli KernelObjects.Check --kernel-abi MeasureClient.Obj newer.Obj
contains 'incompatible kernel ABI marker'
run ./kernelcli KernelObjects.Check Measure.Obj MeasureClient.Obj
reject ./kernelcli KernelObjects.Check MeasureClient.Obj
contains 'unresolved: Measure.Value'
reject ./kernelcli KernelObjects.Check MeasureClient.Obj 'other library.Obj'
contains 'fingerprint mismatch: Measure.Value'
reject ./kernelcli KernelObjects.Check Measure.Obj Measure.Obj
contains 'duplicate definition: Measure.'
reject ./kernelcli KernelObjects.Check Measure.Obj invalid-header
contains 'object check failed'
echo 'PASS: resolving separately compiled references and rejecting missing, duplicate and incompatible symbols'
run env PATH= ./kernelcli KernelCopy.Run "$tmp/static/kernel/amd64/input with spaces" < /dev/null
cmp "$runner" "$tmp/output" || fail 'kernelcli lost filename operand boundaries'
run env PATH= ./kernelcli KernelWC.Run < "$tmp/static/kernel/amd64/words"
cmp "$tmp/static/kernel/amd64/expected" "$tmp/output" || fail 'kernelcli wc dispatch'
reject ./kernelcli KernelCopy.Run missing-input
contains 'cannot open input'
if timeout 15 ./kernelcli KernelWC.RunX > counts 2> error; then fail 'kernelcli accepted command suffix'
else [ "$?" -eq 2 ] || fail 'unexpected unknown-command status'; fi
[ ! -s counts ] && grep -Fq 'unknown command' error || fail 'kernelcli unknown-command diagnostic'
printf 'quoted filename\n' > 'part a|b'
run ./kernelcli -c 'KernelCopy.Run part" a|b"'
cmp 'part a|b' "$tmp/output" || fail 'kernelcli quoted command text'
run ./kernelcli -c 'KernelWC.Run' < "$tmp/static/kernel/amd64/words"
cmp "$tmp/static/kernel/amd64/expected" "$tmp/output" || fail 'kernelcli -c stole command stdin'
reject ./kernelcli -c "KernelCopy.Run ''" < /dev/null
contains 'cannot open input'
printf 'abc\000xyz\n' > 'input > file'
printf 'must be truncated even for shorter data\n' > copied
run ./kernelcli -c 'KernelCopy.Run<"input > file">copied'
[ ! -s "$tmp/output" ] && cmp 'input > file' copied || fail 'binary input/output redirection'
run sh -c 'exec ./kernelcli -c "$1" <&- >&-' sh 'KernelCopy.Run >>copied <"input > file"'
cat 'input > file' 'input > file' > expected
cmp expected copied || fail 'append with inherited stdin/stdout closed'
printf '%s\n' 'KernelCopy.Run > batch-output <"input > file"' 'KernelCopy.Run batch-output' > batch-input
run ./kernelcli < batch-input
cmp 'input > file' "$tmp/output" || fail 'batch redirections affected next command'
reject ./kernelcli -c 'KernelCopy.Run >copied <absent-input'
contains 'cannot redirect input'
cmp copied expected || fail 'truncated output before opening input'
reject ./kernelcli -c 'KernelCopy.Run > absent-dir/output'
contains 'cannot redirect output'
for bad in 'KernelCopy.Run "part a|b' 'KernelWC.Run |' '   ' \
    'KernelCopy.Run >copied >>elsewhere' 'KernelCopy.Run >copied <' 'KernelCopy.Run >copied |' \
    'KernelCopy.Run <one <two' '>copied' 'KernelCopy.Run >""' 'KernelCopy.Run >>>copied' \
    '| KernelWC.Run' 'KernelWC.Run || KernelWC.Run' 'KernelCopy.Run >copied | KernelWC.Run' \
    'KernelCopy.Run | KernelWC.Run <copied' 'KernelCopy.Run | exit' \
    'KernelCopy.Run >copied & extra' 'KernelCopy.Run >copied &&' 'KernelCopy.Run | &' 'exit &' \
    'wait &' 'Shell.Wait | KernelWC.Run' 'wait >copied' \
    "$(awk 'BEGIN { for (i=0;i<4096;i++) printf "x" }')"; do
    if timeout 15 ./kernelcli -c "$bad" > counts 2> error; then fail 'kernelcli accepted invalid command text'
    else [ "$?" -eq 2 ] || fail 'unexpected parse error status'; fi
    [ ! -s counts ] && grep -Fq 'kernelcli:' error || fail 'kernelcli parse error diagnostic'
done
cmp copied expected || fail 'invalid syntax changed a redirection target'
echo 'PASS: redirecting kernel command input and output, truncation, append and prompt isolation'
printf 'file contents\n' > 'shared shell input'
cat > shared.Tool <<'SCRIPT'
System.ShowFile "shared shell input" | Shell.Copy
alias say='System.Show "two words"'
say '' "quoted|operator<&>" > "shared shell output"
System.ShowFile "shared shell output"
System.Ln
Shell.Version
Shell.Clear
SCRIPT
run "$runner" < shared.Tool
cp "$tmp/output" hosted-output
run ./kernelcli < shared.Tool
cmp hosted-output "$tmp/output" || fail 'shared shell commands produced different bytes'
run "$runner" System.Show 'two words' '' 'x|y'
cp "$tmp/output" hosted-output
run ./kernelcli System.Show 'two words' '' 'x|y'
cmp hosted-output "$tmp/output" || fail 'direct System.Show changed argument text'
run ./kernelcli -c 'Shell.Help'
contains 'usage: kernelcli'
printf '%s\n' System.Ln System.Show System.ShowFile > expected
run ./kernelcli System
cmp expected "$tmp/output" || fail 'built-in listing needs a System.Obj'
mkdir -p obj/amd64
printf 'not a kernel object\n' > obj/amd64/System.Obj
run ./kernelcli System
cmp expected "$tmp/output" || fail 'incompatible object obscures built-in listing'
rm obj/amd64/System.Obj
run ./kernelcli Shell
contains 'Shell.Copy'; contains 'Shell.Start'; contains 'Shell.Wait'
reject ./kernelcli System.ShowFile no-such-input
contains 'cannot open file'
echo 'PASS: shared hosted and freestanding shell commands in an unchanged script'
dd if=/dev/zero of='large input' bs=65536 count=32 2>/dev/null
run sh -c 'exec ./kernelcli -c "$1" <&- >&-' sh \
    'KernelCopy.Run <"large input"|KernelCopy.Run -|KernelCopy.Run >"large output"'
cmp 'large input' 'large output' || fail 'streaming pipeline lost bytes or mishandled closed descriptors'
printf '%s\n' 'KernelCopy.Run <"input > file"|KernelCopy.Run >batch-output' 'KernelCopy.Run batch-output' > batch-input
run ./kernelcli < batch-input
cmp 'input > file' "$tmp/output" || fail 'batch pipeline affected the next command'
if timeout 15 ./kernelcli -c 'KernelCopy.Run <"large input"|KernelCopy.Run absent-input' > counts 2> error; then
    fail 'pipeline succeeded after the consumer failed'
else
    status=$?; [ "$status" -eq 1 ] || [ "$status" -eq 141 ] || fail 'pipeline hung or returned unexpected status after reader exit'
fi
echo 'PASS: streaming foreground pipelines, early reader exit and stage failure status'
run python3 "$distribution/tests/background.py" "$plugincli"
printf '%s\n' 'KernelWC.Run > background-count &' 'wait' 'wait' 'KernelCopy.Run background-count' > batch-input
run ./kernelcli < batch-input
printf '0 0 0\n' > expected
cmp expected "$tmp/output" || fail 'background stdin consumed script lines or wait retained an old job'
run ./kernelcli -c 'KernelCopy.Run <"input > file" >background-output &'
cmp 'input > file' background-output || fail '-c returned before the background copy completed'
printf '%s\n' 'KernelCopy.Run <"input > file" >background-eof &' > batch-input
run ./kernelcli < batch-input
cmp 'input > file' background-eof || fail 'batch EOF lost a background job'
echo 'PASS: background pipelines, empty inherited input, wait and session cleanup'
cd "$tmp/static/kernel/amd64"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapArrayProbe.Mod"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapRecordProbe.Mod"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapStart.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=heapprobe --executable Heaps KernelArguments HeapStart
run env LC_ALL=C readelf -lW heapprobe
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'heapprobe needs dynamic loading'; fi
run ./heapprobe extra
echo 'PASS: raw storage, arrays and extensible records in a standalone kernel ELF'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapThreadsProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=heapthreads --executable HeapThreadsProbe
run ./heapthreads
echo 'PASS: concurrent small heap allocations across chunks and separate large mappings'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/HeapSweepProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=heapsweep --executable HeapSweepProbe
run ./heapsweep
echo 'PASS: explicit heap roots, transitive marking, small block reuse and large unmapping'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/StaticRootsProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=staticroots --executable KernelArguments StaticRootsProbe
run env -i ./staticroots
run env AOE_TEST=auxv ./staticroots 'two words' ''
echo 'PASS: locating the entry stack and static ELF globals from the Linux initial stack'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/ImageRootsProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=imageroots --executable ImageRootsProbe
run ./imageroots
echo 'PASS: publishing, visiting and withdrawing loaded image root ranges'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/CollectorProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=collectorprobe --executable KernelArguments CollectorProbe
run timeout 15 ./collectorprobe
echo 'PASS: freestanding collection preserves worker, entry and global roots and reclaims dead heap'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/LoadedCollectorProbe.Mod"
mkdir -p "$tmp/collect-only/obj/amd64"
cp obj/amd64/LoadedCollectorProbe.Obj "$tmp/collect-only/obj/amd64/"
printf 'LoadedCollectorProbe.Check\nLoadedCollectorProbe.Check\nLoadedCollectorProbe.Check\n' > "$tmp/collect-script"
(cd "$tmp/collect-only" && run "$plugincli" < "$tmp/collect-script")
echo 'PASS: loaded commands preserve live image globals during collection and collect again after unload'
echo 'PASS: standalone command dispatch, argument boundaries and status propagation'
run "$runner" < "$distribution/kernel/amd64/streams.Tool"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/StreamsProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=streamsprobe --executable KernelArguments KernelInstances Builtins StreamsProbe
run env LC_ALL=C readelf -lW streamsprobe
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'streamsprobe needs dynamic loading'; fi
run ./streamsprobe
echo 'PASS: unchanged A2 Streams and RealConversions, static initialization and buffered round trips'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/FileStreamsProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=filestreamsprobe --executable KernelArguments KernelInstances Builtins FileStreamsProbe
run ./filestreamsprobe
echo 'PASS: positioned A2 file streams, independent cursors, 64-bit sparse offsets, EOF and I/O errors'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/FileOutputProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=fileoutputprobe --executable KernelArguments KernelInstances Builtins FileOutputProbe
mkdir -p 'output place/blocked'
run ./fileoutputprobe
[ -x 'output place/test.Obj' ] && [ -d 'output place/blocked' ] || fail 'atomic output mode or rename failure'
for file in 'output place'/.aoe-output-*; do
    [ ! -e "$file" ] || fail 'atomic output left a temporary file'
done
echo 'PASS: atomic output commit, abort and rename failure, with the destination directory pinned'
run "$runner" < "$distribution/kernel/amd64/linker.Tool"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/examples/plugin/Measure.Mod" \
    "$distribution/examples/plugin/KernelPlugin.Mod" "$distribution/tests/kernel/NativeLinkProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=nativelinkprobe --executable KernelArguments KernelInstances Builtins NativeLinkProbe
run env LC_ALL=C readelf -lW nativelinkprobe
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'nativelinkprobe needs dynamic loading'; fi
if ./nativelinkprobe; then fail 'native linker accepted an unresolved symbol'
else [ "$?" -eq 4 ] || fail 'native linker failed before checking the unresolved symbol'; fi
[ ! -e native.raw ] || fail 'failed native link wrote output'
run ./nativelinkprobe both
run "$runner" Linker.Link -p=Linux64 --useAll --path=obj/amd64/ --fileName=hosted.raw KernelPlugin
cmp native.raw hosted.raw || fail 'native A2 generic linker differs from hosted raw linker'
echo 'PASS: native A2 ObjectFile and GenericLinker resolve Fox objects and match hosted raw output'
run "$runner" < "$distribution/kernel/amd64/ld.Tool"
ldtree="$tmp/ld-only"
mkdir -p "$ldtree/obj/amd64"
cp kernelld "$ldtree/"
# Only freestanding .Obj files belong in the kernel linker's project.
for file in obj/amd64/*.Obj; do
    case "$file" in */Linker.Obj|*/LinuxAMD64ELF.Obj) continue;; esac
    cp "$file" "$ldtree/obj/amd64/"
done
(
    cd "$ldtree"
    run ./kernelld 'second linker' KernelArguments KernelInstances Builtins KernelLD
    cmp kernelld 'second linker' || fail 'kernel linker disagrees with hosted ELF output'
    run './second linker' third KernelArguments KernelInstances Builtins KernelLD
    cmp 'second linker' third || fail 'successive kernel-linked linkers differ'
    run env LC_ALL=C readelf -lW third
    if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'kernel-linked linker needs dynamic loading'; fi
    run ./third 'kernel shell' KernelArguments KernelInstances KernelCLI
    cmp 'kernel shell' "$tmp/static/kernel/amd64/kernelcli" || fail 'kernel-linked shell differs'
    run './kernel shell' -c 'System.Show linked-on-the-kernel'
    contains 'linked-on-the-kernel'
    reject ./third third KernelPlugin
    contains 'missing opening procedure'
    cmp 'second linker' third || fail 'failed link replaced existing executable'
    cp "$tmp/cli-only/untagged.Obj" obj/amd64/Measure.Obj
    reject ./third incompatible KernelPlugin
    contains 'missing kernel ABI marker'
    [ ! -e incompatible ] || fail 'incompatible object produced an output file'
)
echo 'PASS: kernel-only ELF linker relinks itself and the shell from .Obj files'
run "$runner" < "$distribution/kernel/amd64/files.Tool"
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/FilesInputProbe.Mod"
run ./kernelld filesinputprobe KernelArguments KernelInstances Builtins FilesInputProbe
mkdir "$tmp/files-input"
cp filesinputprobe "$tmp/files-input/"
(
    cd "$tmp/files-input"
    awk 'BEGIN { for (i=0;i<9001;i++) printf "%c",65+i%26 }' > 'source input.Mod'
    printf Z > replacement.Mod
    : > empty.Mod
    mkfifo 'not regular'
    run sh -c 'ulimit -n 16; exec ./filesinputprobe'
)
echo 'PASS: A2 file readers seek through snapshots without retaining file descriptors'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/FilesOutputProbe.Mod"
run ./kernelld filesoutputprobe2 KernelArguments KernelInstances Builtins FilesOutputProbe
mkdir "$tmp/files-output"
cp filesoutputprobe2 "$tmp/files-output/"
(
    cd "$tmp/files-output"
    run sh -c 'ulimit -n 16; exec ./filesoutputprobe2'
    [ -f obj/amd64/empty.Sym ] && [ ! -s obj/amd64/empty.Sym ] || fail 'empty symbol output not published'
    for file in obj/.aoe-output-* obj/amd64/.aoe-output-*; do
        [ ! -e "$file" ] || fail 'Files.Register left a temporary file'
    done
)
echo 'PASS: A2 file writers publish compiler outputs without retained descriptors'
(
    # Keep kernel Fox objects out of the hosted compiler's working directory.
    tree="$tmp/fox/kernel/amd64"
    mkdir -p "$tree" "$tmp/fox/source" "$tmp/fox/symbols/obj/amd64"
    cp -R obj "$tree/"
    for mod in KernelLog Commands Debugging; do cp "$distribution/kernel/amd64/$mod.Mod" "$tree/"; done
    for mod in Options FoxBasic FoxScanner; do cp "$distribution/source/$mod.Mod" "$tmp/fox/source/"; done
    cp kernelld "$tree/"
    cd "$tree"
    run "$runner" < "$distribution/kernel/amd64/fox.Tool"
    cp obj/amd64/*.Sym "$tmp/fox/symbols/obj/amd64/"
    (cd "$tmp/fox/symbols" && run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/FoxScannerProbe.Mod")
    cp "$tmp/fox/symbols/obj/amd64/FoxScannerProbe.Obj" obj/amd64/
    run ./kernelld foxscannerprobe KernelArguments KernelInstances Builtins FoxScannerProbe
    printf '\360\001\004\000MODULE Example; (* nested (* comment *) end *)\nCONST Count = 2AH; Text = "hello";\nEND Example.\n' > 'source input.Mod'
    run ./foxscannerprobe
    contains 'Fox scanner OK'
)
echo 'PASS: native Fox scanner reads source snapshots and reports lexer errors without libc'
run env LC_ALL=C readelf -lW kernelhello
awk '$1 == "LOAD" {n++; if ($7 == "R" && $8 == "E") rx++; if ($7 == "RW" && NF == 8) rw++}
     END {exit !(n == 2 && rx == 1 && rw == 1)}' "$tmp/output" || fail 'expected separate RX and RW loads'
if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'kernelhello needs dynamic loading'; fi
run ./kernelhello
printf 'aoe on the Linux kernel\n' > expected
cmp expected "$tmp/output" || fail 'bad standalone output'
reject sh -c 'exec ./kernelhello >&-'
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple "$distribution/tests/kernel/StackProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=stackprobe --executable StackProbe
run ./stackprobe
printf A > expected
cmp expected "$tmp/output" || fail 'bad guarded stack output'
echo 'PASS: standalone guarded stack allocation, protection and release'
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple "$distribution/tests/kernel/ThreadProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=threadprobe --executable ThreadProbe
run timeout 15 ./threadprobe
echo 'PASS: standalone kernel threads, thread-local stack bounds, stack registration and descriptor reuse'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/SignalProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=signalprobe --executable SignalProbe
run timeout 15 ./signalprobe
echo 'PASS: thread-directed Linux signals, interrupted amd64 registers and rt_sigreturn without libc'
run "$runner" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/PauseProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=pauseprobe --executable PauseProbe
run timeout 15 ./pauseprobe
echo 'PASS: parking all active kernel workers, visiting stack and register roots, and resuming them'
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple "$distribution/tests/kernel/MutexProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=mutexprobe --executable MutexProbe
run timeout 15 ./mutexprobe
echo 'PASS: kernel threads sharing a futex mutex under contention'
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple "$distribution/tests/kernel/NotificationProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=notificationprobe --executable NotificationProbe
run timeout 15 ./notificationprobe
echo 'PASS: early signals and repeated kernel thread notifications'
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple "$distribution/tests/kernel/MonitorProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=monitorprobe --executable MonitorProbe
run timeout 15 ./monitorprobe
echo 'PASS: kernel monitor predicate selection and handoff before re-entry'
run "$runner" Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors "$distribution/tests/kernel/PipeProbe.Mod"
run "$runner" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=pipeprobe --executable KernelInstances PipeProbe
run timeout 15 ./pipeprobe
echo 'PASS: shared kernel pipe, ring wraparound, draining EOF and reader abandonment'
cd "$tmp/work"
echo 'PASS: static Linux amd64 startup, cross-module call and exit status'

# Compile an unchanged polpo module in isolation, then import and execute it
# from aoe. Keep it separate from aoe's own modified module of the same name.
mkdir "$tmp/polpo-compat"
cd "$tmp/polpo-compat"
run "$runner" Compiler.Compile "$distribution/tests/polpo/regex.Mod"
run "$runner" Compiler.Compile "$distribution/tests/polpo/RegexCompatibility.Mod"
[ -f obj/amd64/regex.Obj ] && [ -f obj/amd64/regex.Sym ] || fail 'missing polpo compatibility module files'
run "$runner" RegexCompatibility.Run
contains 'polpo regex compatibility passed'
cd "$tmp/work"
echo 'PASS: compile and run an unchanged polpo module through aoe'

cat > CommandProbe.Mod <<'MODULE'
MODULE CommandProbe;
IMPORT C := Commands, Files;
TYPE ContextAlias = C.Context;
  Other = OBJECT
    PROCEDURE Method*;
    END Method;
  END Other;
VAR marker: Files.File;
PROCEDURE NoArguments*;
END NoArguments;
PROCEDURE WithContext*(context: C.Context);
END WithContext;
PROCEDURE WithAlias*(context: ContextAlias);
END WithAlias;
PROCEDURE Get*(context: C.Context);
END Get;
PROCEDURE ScalarArgument*(value: SIGNED32);
END ScalarArgument;
PROCEDURE OtherArgument*(value: Other);
END OtherArgument;
PROCEDURE AnyArgument*(value: ANY);
END AnyArgument;
PROCEDURE MultipleArguments*(a, b: C.Context);
END MultipleArguments;
PROCEDURE ReturnedObject*(): Other;
BEGIN RETURN NIL END ReturnedObject;
PROCEDURE ReturnedContext*(context: C.Context): C.Context;
BEGIN RETURN context END ReturnedContext;
PROCEDURE Private;
END Private;
BEGIN marker := Files.New("command-info-initialized"); Files.Register(marker);
END CommandProbe.
MODULE
run "$runner" Compiler.Compile CommandProbe.Mod
run "$runner" CommandProbe
printf 'CommandProbe.Get\nCommandProbe.NoArguments\nCommandProbe.WithAlias\nCommandProbe.WithContext\n' > expected-commands
tr -d '\r' < "$tmp/output" > actual-commands
cmp expected-commands actual-commands || fail 'command discovery differs from callable signatures'
[ ! -e command-info-initialized ] || fail 'command discovery initialized a module'
# Completion must work from object metadata alone, not depend on symbol files.
mv obj/amd64/CommandProbe.Sym CommandProbe.symbol-backup
run "$runner" CommandProbe
tr -d '\r' < "$tmp/output" > actual-commands
cmp expected-commands actual-commands || fail 'command discovery needs symbol files'
[ ! -e command-info-initialized ] || fail 'binary-only discovery initialized a module'
run "$runner" CommandProbe.Get
[ -e command-info-initialized ] || fail 'fixture command did not initialize its module'
run "$runner" CommandProbe.WithAlias
run "$runner" CommandProbe.NoArguments
run "$runner" Clock
[ ! -s "$tmp/output" ] || fail 'Clock exports non-command procedures as commands'
run "$runner" System
cp "$tmp/output" expected-static-commands
mkdir -p "$tmp/static-only/bin/amd64"
cp "$runner" "$tmp/static-only/bin/amd64/aoe"
run "$tmp/static-only/bin/amd64/aoe" System
cmp expected-static-commands "$tmp/output" || fail 'loaded command-table fallback differs from object metadata'
reject "$runner" CommandProbe.ScalarArgument
reject "$runner" CommandProbe.ReturnedContext
echo 'PASS: signature-based command discovery, type aliases, binary-only metadata and no initializer side effects'

cat > ShellProbe.Mod <<'MODULE'
MODULE ShellProbe;
IMPORT Commands;
TYPE Gate = OBJECT
VAR released: BOOLEAN;
  PROCEDURE Release;
  BEGIN {EXCLUSIVE} released := TRUE END Release;
  PROCEDURE Wait;
  BEGIN {EXCLUSIVE} AWAIT(released) END Wait;
END Gate;
VAR gate: Gate;
PROCEDURE Block*(context: Commands.Context);
BEGIN gate.Wait; context.out.String("background finished"); context.out.Ln END Block;
PROCEDURE Release*;
BEGIN gate.Release END Release;
PROCEDURE Fail*(context: Commands.Context);
BEGIN context.result := Commands.CommandError END Fail;
PROCEDURE Trap*(context: Commands.Context);
BEGIN ASSERT(context = NIL) END Trap;
BEGIN NEW(gate);
END ShellProbe.
MODULE
run "$runner" Compiler.Compile ShellProbe.Mod
dd if=/dev/zero of=large.bin bs=1024 count=80 2>/dev/null
cat > "$tmp/input" <<'SCRIPT'
System.Show first>"pipe output.txt"
System.Show second >> "pipe output.txt"
Shell.Copy < "pipe output.txt" | Shell.Copy | Shell.Copy > copied.txt
Shell.Copy < large.bin | Shell.Copy | Shell.Copy > binary-copy.bin
Shell.Copy < large.bin | Shell.Copy > background-copy.bin &
ShellProbe.Block > background.txt &
System.Show foreground > foreground.txt
ShellProbe.Release
wait
System.ShowFile background.txt
SCRIPT
run "$runner" < "$tmp/input"
contains 'background finished'
printf ' first second' > expected.txt
cmp expected.txt copied.txt || fail 'pipes, append or quoted redirection failed'
cmp large.bin binary-copy.bin || fail 'large binary pipeline differs'
cmp large.bin background-copy.bin || fail 'background pipeline differs'
[ -s foreground.txt ] || fail 'background command blocked the shell'
printf 'System.Show replacement > copied.txt\n' > "$tmp/input"
run "$runner" < "$tmp/input"
printf ' replacement' > expected.txt
cmp expected.txt copied.txt || fail 'output redirection did not truncate'
printf 'Shell.Copy < missing-input\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
printf 'ShellProbe.Fail | Shell.Copy\nSystem.Show still-running\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
if grep -Fq still-running "$tmp/output"; then fail 'pipeline error did not stop script'; fi
# A consumer that exits, fails or traps must unblock a producer with a full pipe.
printf 'Shell.Copy < large.bin | System.Show done\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
printf 'Shell.Copy < large.bin | MissingModule.Run\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
printf 'Shell.Copy < large.bin | ShellProbe.Trap\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
printf 'ShellProbe.Fail &\nwait\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
printf 'Shell.Copy > background-input.txt &\nwait\nSystem.Show did-not-steal-input\n' > "$tmp/input"
run "$runner" < "$tmp/input"
contains did-not-steal-input
[ ! -s background-input.txt ] || fail 'background command consumed shell input'
for bad in '| System.Time' 'System.Time |' 'System.Time &&' 'System.Time >' \
    'System.Time > a > b' 'System.Time | Shell.Copy < large.bin' \
    'System.Time > a | Shell.Copy' 'System.Time > ""' 'System.Show "unterminated' 'wait &'; do
    printf '%s\n' "$bad" > "$tmp/input"
    reject "$runner" < "$tmp/input"
done
printf '%s\n' 'System.Show "quoted|operator<&>" > quoted.txt' 'System.ShowFile quoted.txt' > "$tmp/input"
run "$runner" < "$tmp/input"
contains 'quoted|operator<&>'
cat > "$tmp/input" <<'SCRIPT'
alias cat=System.ShowFile
alias greet='System.Show alias-persisted'
alias chain=greet initial
chain extra
savealias "saved aliases.Tool"
alias remembered=System.Time
savealias
alias cat
unalias greet
loadalias "saved aliases.Tool"
cat Hello.Mod
alias
SCRIPT
run "$runner" < "$tmp/input"
contains 'alias-persisted initial extra'
contains 'MODULE Hello;'
contains 'alias cat=System.ShowFile'
grep -Fq 'alias remembered=System.Time' 'saved aliases.Tool' || fail 'savealias forgot the last filename'
printf 'loadalias "saved aliases.Tool"\n' > 'startup config.Tool'
run "$runner" '--config="startup config.Tool"' greet later
contains 'alias-persisted later'
printf 'System.Show automatic-alias\n' > automatic.Tool
printf 'auto=System.ShowFile automatic.Tool\n' > Shell.Alias
run "$runner" auto
contains automatic-alias
printf 'MissingModule.Run\n' > bad-config.Tool
reject "$runner" --config=bad-config.Tool System.Show should-not-start
if grep -Fq should-not-start "$tmp/output"; then fail 'failed config still launched command'; fi
printf 'alias a=b\nalias b=a\na\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
contains 'alias expansion cycle'
printf 'System.Show script-file\n' > commands.Tool
run "$runner" Shell.Source commands.Tool
contains script-file
printf 'System.Show after-file\n' > "$tmp/input"
run "$runner" Shell.RunFile commands.Tool < "$tmp/input"
contains script-file
contains after-file
printf 'MissingModule.Run\nSystem.Show should-not-run\n' > bad-script.Tool
reject "$runner" Shell.Source bad-script.Tool
if grep -Fq should-not-run "$tmp/output"; then fail 'source continued after failure'; fi
printf 'wait\n' > nested-wait.Tool
printf 'Shell.Source nested-wait.Tool &\nwait\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
contains 'wait cannot run inside a background command'
printf 'Shell.Copy > absent-directory/output.txt\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
awk 'BEGIN { for (i=0;i<4100;i++) printf "x"; printf "\nSystem.Show should-not-run\n" }' > long.Tool
reject "$runner" Shell.Source long.Tool
contains 'input line too long'
if grep -Fq should-not-run "$tmp/output"; then fail 'source continued after overlong line'; fi
printf 'System.Show nested-shell\nexit\nSystem.Show should-not-run\n' > nested.Tool
printf 'batch < nested.Tool\nSystem.Show outer-shell\n' > "$tmp/input"
run "$runner" < "$tmp/input"
contains nested-shell
contains outer-shell
if grep -Fq should-not-run "$tmp/output"; then fail 'exit did not leave nested shell'; fi
run "$runner" System.Show 'literal|operator'
contains 'literal|operator'
echo 'PASS: pipes, redirection, background/wait, aliases, config, scripts and nested shells'

printf 'Alpha\r\nbeta\nALPHA\romega' > grep-input.txt
run "$runner" grep.Word -i alpha < grep-input.txt
printf 'Alpha\nALPHA\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep literal case-insensitive stdin search failed'
run "$runner" grep.Regex -vn '^ALPHA$' < grep-input.txt
printf '1:Alpha\n2:beta\n4:omega\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep inverted numbered search or line endings failed'
printf 'Shell.Copy < grep-input.txt | grep.Word -i alpha | grep.Regex -v "^ALPHA$"\n' > "$tmp/input"
run "$runner" < "$tmp/input"
printf 'Alpha\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'concurrent grep stages share state or fail to stream'
run "$runner" grep.Word -n beta grep-input.txt
printf 'grep-input.txt:2:beta\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep file search failed'
run "$runner" grep.Word -l beta grep-input.txt
printf 'grep-input.txt\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep matching filenames failed'
cp grep-input.txt 'grep file.txt'
run "$runner" grep.Word beta '"grep file.txt"'
contains 'grep file.txt:beta'
run "$runner" grep.Word beta '"grep-*.txt"'
contains 'grep-input.txt:beta'
run "$runner" grep.Word beta '"grep-?????.txt"'
contains 'grep-input.txt:beta'
run "$runner" grep.Word beta - < grep-input.txt
printf 'beta\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep explicit stdin operand failed'
run "$runner" grep.Word '""' < grep-input.txt
printf 'Alpha\nbeta\nALPHA\nomega\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep empty literal pattern failed'
printf '\nnonempty\r\n\rfinal' > grep-empty.txt
run "$runner" grep.Regex '"^$"' < grep-empty.txt
printf '\n\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep blank-line matching failed'
printf '7\n123\na.b\nab\n-flag\n' > grep-regex.txt
run "$runner" grep.Regex '"^[0-9]+$"' < grep-regex.txt
printf '7\n123\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep repeated character classes failed'
run "$runner" grep.Regex '"^a\.+b$"' < grep-regex.txt
printf 'a.b\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep repeated escaped characters failed'
run "$runner" grep.Regex '"^[^a-z-]+$"' < grep-regex.txt
printf '7\n123\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep negated character classes failed'
run "$runner" grep.Word -- -flag < grep-regex.txt
contains '-flag'
printf '^$[].*+?\\\n' > grep-literal.txt
run "$runner" grep.Word '"^$[].*+?\"' < grep-literal.txt
cmp grep-literal.txt "$tmp/output" || fail 'grep literal metacharacters failed'
awk 'BEGIN { for (i=0;i<20000;i++) printf "x"; printf "needle\n" }' > grep-long.txt
printf 'Shell.Copy < grep-long.txt | grep.Word needle | grep.Word -l needle\n' > "$tmp/input"
run "$runner" < "$tmp/input"
printf '(standard input)\n' > expected-grep.txt
cmp expected-grep.txt "$tmp/output" || fail 'grep filenames-only pipeline failed to drain input'
run "$runner" grep.Word needle < grep-long.txt
cmp grep-long.txt "$tmp/output" || fail 'grep truncated a long line'
reject "$runner" grep.Word absent < grep-input.txt
[ ! -s "$tmp/output" ] || fail 'grep no-match result printed a diagnostic'
reject "$runner" grep.Word '""' < /dev/null
reject "$runner" grep.Word
reject "$runner" grep.Word -z pattern
reject "$runner" grep.Word beta missing-grep-file.txt
contains 'grep: cannot open'
reject "$runner" grep.Word beta '"missing-grep-*.txt"'
contains 'grep: no files matched'
reject "$runner" grep.Word beta .
contains 'grep: is a directory'
for expression in '[' '[a' '[]' '[^]' '*' 'a**' '[a]++' '\'; do
    reject "$runner" grep.Regex "\"$expression\"" < grep-input.txt
    contains 'grep: invalid pattern'
done
awk 'BEGIN { for (i=0;i<256;i++) printf "x" }' > grep-pattern.txt
expression=$(cat grep-pattern.txt)
reject "$runner" grep.Regex "$expression" < grep-input.txt
contains 'grep: invalid pattern'
printf 'ab\000cd\n' > grep-nul.txt
reject "$runner" grep.Word ab < grep-nul.txt
contains 'grep: NUL byte'
printf 'grep.Word absent < grep-input.txt\nSystem.Show should-not-run\n' > "$tmp/input"
reject "$runner" < "$tmp/input"
if grep -Fq should-not-run "$tmp/output"; then fail 'grep no-match did not stop batch execution'; fi
run "$runner" grep
contains grep.Word
contains grep.Regex
run "$runner" regex
[ ! -s "$tmp/output" ] || fail 'regex exports non-command procedures as commands'
echo 'PASS: grep literal/regex filters, concurrent pipes, files/globs, options, long lines and errors'

mkdir -p "$tmp/relocated tools/bin/amd64" "$tmp/relocated tools/obj"
cp "$runner" "$tmp/relocated tools/bin/amd64/aoe"
cp -R "$distribution/obj/amd64" "$tmp/relocated tools/obj/amd64"
cp Hello.Mod 'source with spaces.Mod'
run "$tmp/relocated tools/bin/amd64/aoe" Compiler.Compile '"source with spaces.Mod"'
contains 'Hello done.'
run "$tmp/relocated tools/bin/amd64/aoe" Hello.Run
contains 'Hello from an Active Oberon CLI object!'
ln -s "$tmp/relocated tools/bin/amd64/aoe" "$tmp/aoe-link"
run "$tmp/aoe-link" Hello.Run
contains 'Hello from an Active Oberon CLI object!'
echo 'PASS: relocated bin/amd64 + obj/amd64 installation, symlinks and paths containing spaces'

mkdir "$tmp/selfhost"
cp "$distribution/build.Tool" "$tmp/selfhost/"
cp -R "$distribution/bin" "$distribution/obj" "$distribution/source" "$tmp/selfhost/"
cd "$tmp/selfhost"
run ./bin/amd64/aoe < build.Tool
contains 'Link successful'
[ -x bin/amd64/aoe ] || fail 'rebuilt runner is not executable'
run ./bin/amd64/aoe System.Show rebuilt
contains rebuilt
# These aliases are provided by the rebuilt compiler, not the bootstrap runner.
run ./bin/amd64/aoe Compiler.Compile "$distribution/tests/polpo/PolpoTypes.Mod"
run ./bin/amd64/aoe Compiler.Compile "$distribution/tests/polpo/PolpoTypesTest.Mod"
run ./bin/amd64/aoe PolpoTypesTest.Run
contains 'polpo type aliases passed'
run ./bin/amd64/aoe Compiler.Compile "$distribution/tests/LinuxRuntimeTypes.Mod"
run ./bin/amd64/aoe LinuxRuntimeTypes.Run
contains 'Linux runtime type layouts passed'
# The fixture modules are not part of the distribution or determinism comparison.
rm obj/amd64/PolpoTypes.Obj obj/amd64/PolpoTypes.Sym obj/amd64/PolpoTypesTest.Obj obj/amd64/PolpoTypesTest.Sym
rm obj/amd64/LinuxRuntimeTypes.Obj obj/amd64/LinuxRuntimeTypes.Sym
echo 'PASS: rebuilt compiler supports polpo fixed-width type aliases across modules'
echo 'PASS: Linux amd64 runtime type layouts'
# Exercise the new backend with the freshly built compiler and the isolated
# simple-metadata runtime prepared above, not the hosted Objects module.
cd "$tmp/static/kernel/amd64"
rebuilt="$tmp/selfhost/bin/amd64/aoe"
fixture="$distribution/tests/kernel/LanguageMonitorProbe.Mod"
reject "$rebuilt" Compiler.Compile --kernelMonitors "$fixture"
contains 'kernel monitors require non-cooperative simple metadata'
run "$rebuilt" Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors "$fixture"
run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=languageprobe --executable KernelMonitors LanguageMonitorProbe
run timeout 15 ./languageprobe
echo 'PASS: compiled module EXCLUSIVE and AWAIT on kernel threads'
run "$rebuilt" Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors "$distribution/tests/kernel/InstanceProbe.Mod"
run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=instanceprobe --executable KernelInstances InstanceProbe
run timeout 15 ./instanceprobe
echo 'PASS: independent kernel object monitors and receiver-specific AWAIT'
run "$rebuilt" Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors "$distribution/tests/kernel/ActivityWorkers.Mod"
run "$rebuilt" Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors "$distribution/tests/kernel/ActivityProbe.Mod"
run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=activityprobe --executable KernelInstances ActivityProbe
run timeout 15 ./activityprobe
echo 'PASS: separately compiled active bodies on kernel threads, initialization, AWAIT and join'
(
    tree="$tmp/wide/kernel/amd64"
    symbols="$tmp/wide-symbols"
    mkdir -p "$tree" "$tmp/wide/source" "$symbols/obj/amd64"
    cp "$distribution"/kernel/amd64/*.Mod "$tree/"
    cp "$distribution"/source/*.Mod "$tmp/wide/source/"
    {
        for recipe in build streams linker files ld fox; do
            sed 's/-p=KernelAMD64 /-p=KernelAMD64Wide /g' "$distribution/kernel/amd64/$recipe.Tool"
        done
        cat "$distribution/kernel/amd64/parser.Tool" "$distribution/kernel/amd64/checker.Tool" \
            "$distribution/kernel/amd64/backend.Tool"
    } > "$tree/wide.Tool"
    cd "$tree"
    run "$rebuilt" < wide.Tool
    cp obj/amd64/*.Sym "$symbols/obj/amd64/"
    (
        cd "$symbols"
        reject "$rebuilt" Compiler.Compile -p=KernelAMD64 "$distribution/tests/kernel/DeepTypes.Mod"
        contains 'maximal extension level exceeded'
        run "$rebuilt" Compiler.Compile -p=KernelAMD64Wide \
            "$distribution/tests/kernel/DeepTypes.Mod" "$distribution/tests/kernel/FoxParserProbe.Mod" \
            "$distribution/tests/kernel/FoxCheckerProbe.Mod"
    )
    cp "$symbols"/obj/amd64/*.Obj obj/amd64/
    run ./kernelld foxparserprobe KernelArguments KernelInstances Builtins FoxParserProbe
    run "$tmp/static/kernel/amd64/kernelld" parserfromv1 KernelArguments KernelInstances Builtins FoxParserProbe
    cmp foxparserprobe parserfromv1 || fail 'v1 and v2 kernel linkers disagreed on a uniform v2 image'
    run env LC_ALL=C readelf -lW foxparserprobe
    if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'foxparserprobe needs dynamic loading'; fi
    cat > 'source input.Mod' <<'MODULE'
MODULE Example IN TEST;
IMPORT Clock, A := Alias IN TEST;
#IF AMD64 THEN
CONST Choice = 2AH;
#ELSE
CONST Wrong = 0;
#END
VAR value: SIGNED32;
PROCEDURE Get*(): SIGNED32;
BEGIN RETURN Choice END Get;
BEGIN value := Get() END Example.
MODULE
    run ./foxparserprobe
    contains 'Fox parser OK'
    run ./kernelld foxcheckerprobe KernelArguments KernelInstances Builtins FoxCheckerProbe
    run env LC_ALL=C readelf -lW foxcheckerprobe
    if grep -Eq 'INTERP|DYNAMIC' "$tmp/output"; then fail 'foxcheckerprobe needs dynamic loading'; fi
    [ ! -e obj/amd64/TEST-Provider.Sym ] || fail 'checker probe symbol file already exists'
    run ./foxcheckerprobe
    contains 'Fox checker OK'
    [ -s obj/amd64/TEST-Provider.Sym ] || fail 'checker probe did not publish .Sym'
    run ./kernelld kernelcc KernelArguments KernelInstances Builtins KernelCC
    run env LC_ALL=C readelf -lWd kernelcc
    if grep -Eq 'INTERP|DYNAMIC|NEEDED' "$tmp/output"; then fail 'kernelcc needs dynamic loading'; fi
    (
        mkdir "$tmp/native-compile" "$tmp/hosted-compile"
        cd "$tmp/hosted-compile"
        cp "$distribution/tests/kernel/DeepTypes.Mod" 'deep source.Mod'
        run "$rebuilt" Compiler.Compile -p=KernelAMD64Wide --frontEnd=Oberon --symbolFile=Textual --objectFile=Generic '"deep source.Mod"'
        cd "$tmp/native-compile"
        cp "$distribution/tests/kernel/DeepTypes.Mod" 'deep source.Mod'
        run "$tree/kernelcc" --frontEnd=Oberon --symbolFile=Textual --objectFile=Generic 'deep source.Mod'
        contains 'DeepTypes done.'
        for ext in Obj Sym; do
            cmp "obj/amd64/DeepTypes.$ext" "$tmp/hosted-compile/obj/amd64/DeepTypes.$ext" || fail "native DeepTypes.$ext differs"
        done
        printf 'MODULE DeepTypes; VAR n: SIGNED32; BEGIN n := TRUE END DeepTypes.\n' > Bad.Mod
        reject "$tree/kernelcc" Bad.Mod
        contains 'incompatible assignment'
        for ext in Obj Sym; do
            cmp "obj/amd64/DeepTypes.$ext" "$tmp/hosted-compile/obj/amd64/DeepTypes.$ext" || fail "failed compile changed DeepTypes.$ext"
        done
    )
    bootstrap=$tree
    for generation in 1 2; do
        next="$tmp/wide/native$generation/amd64"
        mkdir -p "$next"
        cp "$distribution"/kernel/amd64/*.Mod "$distribution"/kernel/amd64/*.Tool "$next/"
        (
            cd "$next"
            if [ "$generation" -eq 1 ]; then
                run sh "$distribution/kernel/amd64/selfhost.sh" "$bootstrap/kernelcc" "$bootstrap/kernelld"
            else
                run env PATH= /bin/sh "$distribution/kernel/amd64/selfhost.sh" --shell "$bootstrap/kernelcli"
            fi
        )
        bootstrap=$next
    done
    first="$tmp/wide/native1/amd64"
    for file in kernelcc kernelld kernelcli; do
        cmp "$first/$file" "$bootstrap/$file" || fail "native generations differ: $file"
    done
    diff -qr "$first/obj/amd64" "$bootstrap/obj/amd64" || fail 'native generations produced different objects or symbols'
    (
        preview="$tmp/preview staging"
        stager="$distribution/kernel/amd64/stage-preview.sh"
        run sh "$stager" "$bootstrap" "$distribution" "$preview"
        reject sh "$stager" "$bootstrap" "$distribution" "$preview"
        contains 'destination already exists'
        mv "$preview" "$tmp/moved preview"
        preview="$tmp/moved preview"
        cmp "$bootstrap/kernelcli" "$preview/bin/amd64/aoe" || fail 'preview did not stage native aoe'
        cmp "$runner" "$preview/hosted/bin/amd64/aoec" || fail 'preview did not preserve hosted aoec'
        run env LC_ALL=C readelf -lWd "$preview/bin/amd64/aoe"
        if grep -Eq 'INTERP|DYNAMIC|NEEDED' "$tmp/output"; then fail 'preview aoe needs dynamic loading'; fi
        run env LC_ALL=C readelf -lW "$preview/hosted/bin/amd64/aoec"
        contains INTERP
        mkdir "$tmp/preview native project" "$tmp/preview hosted project"
        (
            cd "$tmp/preview native project"
            run env PATH= "$preview/aoe" Compiler.Compile "$distribution/examples/Hello.Mod"
            run env PATH= "$preview/aoe" Hello.Run
            contains 'Hello from an Active Oberon CLI object!'
            run env PATH= "$preview/aoe" Compiler.Compile "$distribution/tests/kernel/MappedSeed.Mod" \
                "$distribution/tests/kernel/MappedCounter.Mod" \
                "$distribution/tests/kernel/MappedPeer.Mod" \
                "$distribution/tests/kernel/MappingProbe.Mod" "$distribution/tests/kernel/RetainedProbe.Mod"
            run env PATH= "$preview/aoe" Linker.Link --executable --fileName=mapping-probe \
                KernelArguments KernelInstances Builtins MappingProbe
            run env PATH= "$preview/aoe" Linker.Link --executable --fileName=retained-probe \
                KernelArguments KernelInstances Builtins RetainedProbe
            mkdir mismatch
            (
                cd mismatch
                cat > MappedSeed.Mod <<'MODULE'
MODULE MappedSeed;
PROCEDURE Get*(): SIGNED64;
BEGIN RETURN 40 END Get;
END MappedSeed.
MODULE
                cat > MappedMismatch.Mod <<'MODULE'
MODULE MappedMismatch;
IMPORT MappedSeed;
VAR value: SIGNED64;
PROCEDURE Check*;
BEGIN value := MappedSeed.Get() END Check;
END MappedMismatch.
MODULE
                run env PATH= "$preview/aoe" Compiler.Compile MappedSeed.Mod MappedMismatch.Mod
            )
            cp mismatch/obj/amd64/MappedMismatch.Obj obj/amd64/
            rm obj/amd64/MappedCounter.Sym obj/amd64/MappedPeer.Sym obj/amd64/MappedSeed.Sym
            run timeout 15 ./mapping-probe
            run timeout 15 ./retained-probe mismatch
            contains 'fingerprint mismatch: MappedSeed.Get'
            printf 'MappedSeed.Bump\n' > 'setup file.Tool'
            printf '40\r\n' > separate
            printf '41\r\n' > from_config
            run env PATH= "$preview/aoe" '--config=setup file.Tool' MappedPeer.Show
            cmp separate "$tmp/output" || fail 'module retention was enabled by default'
            run env PATH= "$preview/aoe" --retain-modules '--config=setup file.Tool' MappedPeer.Show
            cmp from_config "$tmp/output" || fail 'foreground argv did not share the configuration state'
            run env PATH= "$preview/aoe" --retain-modules '--config=setup file.Tool' -c 'MappedPeer.Show'
            cmp from_config "$tmp/output" || fail 'foreground -c did not share the configuration state'
            printf 'MappedPeer.Bump\nMappedPeer.Show\nexit\n' > nested.Tool
            printf 'x' > 'input file'
            cat > retained.Tool <<'TOOL'
MappedPeer.Status
alias bump=MappedPeer.Bump
bump
MappedPeer.Show > "state file"
MappedPeer.Show | Shell.Copy > "pipeline file"
MappedPeer.Show > "background file" &
wait
System.DoCommands 'MappedPeer.Bump~'
batch < nested.Tool > "nested file"
MappedPeer.ReadInput < "input file" > "copied input"
MappedPeer.Show >> "state file"
System.Show outside
TOOL
            run env PATH= "$preview/aoe" --retain-modules '--config=setup file.Tool' < retained.Tool
            printf ' outside' > expected
            cmp expected "$tmp/output" || fail 'retained redirections changed shell output'
            printf '42\r\n44\r\n' > expected
            cmp expected 'state file' || fail 'retained foreground commands did not share module state'
            printf '44\r\n' > expected
            cmp expected 'nested file' || fail 'nested shell did not share retained state'
            cmp separate 'pipeline file' || fail 'pipeline unexpectedly used retained state'
            cmp separate 'background file' || fail 'background job unexpectedly used retained state'
            cmp 'input file' 'copied input' || fail 'retained command could not read redirected input'
            status=0
            env PATH= "$preview/aoe" --retain-modules MappedPeer.Status fail || status=$?
            [ "$status" -eq 255 ] || fail 'retained argv command did not preserve exit status'
            cat > inspect.Tool <<'TOOL'
System.ListModules > empty-registry
MappedPeer > on-disk-commands
System.IsLoaded MappedPeer > not-loaded
MappedPeer.Bump
System.ListModules | Shell.Copy > loaded
System.ListModules -lr > reversed
System.ListCommands MappedSeed | Shell.Copy > live-commands
System.IsLoaded MappedPeer > is-loaded &
wait
TOOL
            run env PATH= "$preview/aoe" --retain-modules < inspect.Tool
            [ ! -s empty-registry ] || fail 'empty session listed retained modules'
            grep -Fxq MappedPeer.Bump on-disk-commands || fail 'bare listing did not find the on-disk object'
            printf 'Module MappedPeer is not loaded.\r\n' > expected
            cmp expected not-loaded || fail 'metadata discovery altered session state'
            printf ' MappedSeed MappedPeer' > expected
            cmp expected loaded || fail 'pipeline did not see the dependency-first module registry'
            printf '\r\nMappedPeer\r\nMappedSeed' > expected
            cmp expected reversed || fail 'retained module list did not honor -lr'
            printf 'MappedSeed.Bump\nMappedSeed.Read\nMappedSeed.Reset\n' > expected
            tr -d '\r' < live-commands | LC_ALL=C sort > actual
            cmp expected actual || fail 'retained command list did not follow checked signatures'
            printf 'Module MappedPeer is loaded.\r\n' > expected
            cmp expected is-loaded || fail 'background introspection did not see the fork-time registry'
            run env PATH= "$preview/aoe" --retain-modules '--config=setup file.Tool' System.IsLoaded MappedSeed
            contains 'Module MappedSeed is loaded.'
            reject env PATH= "$preview/aoe" --retain-modules System.ListCommands MappedPeer
            contains 'Module not found'
            reject env PATH= "$preview/aoe" System.ListModules --crc
            contains 'Unknown option'
            cat > LoadMarker.Mod <<'MODULE'
MODULE LoadMarker;
END LoadMarker.
MODULE
            cat > LoadData.Mod <<'MODULE'
MODULE LoadData;
VAR counter*: SIGNED32;
END LoadData.
MODULE
            cat > LoadBody.Mod <<'MODULE'
MODULE LoadBody;
IMPORT MappedSeed, LoadData;
BEGIN MappedSeed.Bump; INC(LoadData.counter)
END LoadBody.
MODULE
            # Only the compiler needs the imported interface, not System.Load.
            run env PATH= "$preview/aoe" Compiler.Compile "$distribution/tests/kernel/MappedSeed.Mod" \
                LoadMarker.Mod LoadData.Mod LoadBody.Mod
            rm obj/amd64/MappedSeed.Sym obj/amd64/LoadMarker.Sym obj/amd64/LoadData.Sym obj/amd64/LoadBody.Sym
            cat > explicit-load.Tool <<'TOOL'
System.Load LoadMarker > load-log
System.Load LoadData >> load-log
alias load=System.Load
load MappedSeed >> load-log
System.Load MappedSeed >> load-log
System.DoCommands 'System.Load LoadBody~' > legacy-log
System.IsLoaded LoadBody > loaded-body
System.ListCommands LoadBody > body-commands
System.Load LoadBody >> load-log
System.Load MappedPeer >> load-log
MappedPeer.Show > after-load
TOOL
            run env PATH= "$preview/aoe" --retain-modules < explicit-load.Tool
            printf 'LoadMarker loaded.\r\nLoadData loaded.\r\nMappedSeed loaded.\r\nMappedSeed is already loaded.\r\nLoadBody is already loaded.\r\nMappedPeer loaded.\r\n' > expected
            cmp expected load-log || fail 'explicit loads or duplicate detection differed'
            printf 'LoadBody loaded.\r\n' > expected
            cmp expected legacy-log || fail 'legacy recipe did not retain its loaded module'
            printf 'Module LoadBody is loaded.\r\n' > expected
            cmp expected loaded-body || fail 'module with no commands was not retained'
            [ ! -s body-commands ] || fail 'load-only module unexpectedly listed commands'
            cmp from_config after-load || fail 'explicit load reran an initializer or did not finish its worker'
            reject env PATH= "$preview/aoe" System.Load LoadBody
            contains 'start aoe with --retain-modules'
            reject env PATH= "$preview/aoe" --retain-modules System.Load Missing
            contains 'Could not load module Missing'
            reject env PATH= "$preview/aoe" --retain-modules System.Load MappedPeer.Show
            contains 'Expected one module name'
            for line in 'System.Load LoadBody | Shell.Copy' 'System.Load LoadBody &'; do
                status=0
                env PATH= "$preview/aoe" --retain-modules -c "$line" > "$tmp/output" 2>&1 || status=$?
                [ "$status" -eq 2 ] || fail "accepted non-foreground load: $line"
                contains 'cannot pipe or background a module load'
            done
        )
        (
            cd "$tmp/preview hosted project"
            run "$preview/aoec" Compiler.Compile "$distribution/examples/Hello.Mod"
            run "$preview/aoec" Hello.Run
            contains 'Hello from an Active Oberon CLI object!'
        )
        next="$tmp/wide/preview rebuild/amd64"
        mkdir -p "$next"
        cp "$distribution"/kernel/amd64/*.Mod "$distribution"/kernel/amd64/*.Tool "$next/"
        (
            cd "$next"
            run env PATH= /bin/sh "$distribution/kernel/amd64/selfhost.sh" --shell "$preview/aoe"
        )
        for file in kernelcli kernelcc kernelld; do
            cmp "$bootstrap/$file" "$next/$file" || fail "installed bootstrap generated a different $file"
        done
        diff -qr "$bootstrap/obj/amd64" "$next/obj/amd64" || fail 'installed bootstrap generated different objects or symbols'
        mkdir -p "$tmp/bad-wide/obj/amd64"
        cp "$bootstrap/kernelcli" "$bootstrap/kernelcc" "$bootstrap/kernelld" "$tmp/bad-wide/"
        cp "$bootstrap"/obj/amd64/* "$tmp/bad-wide/obj/amd64/"
        cp "$tmp/static/kernel/amd64/obj/amd64/KernelArguments.Obj" "$tmp/bad-wide/obj/amd64/"
        reject sh "$stager" "$tmp/bad-wide" "$distribution" "$tmp/rejected preview"
        contains 'does not declare the wide kernel ABI'
        [ ! -e "$tmp/rejected preview" ] || fail 'mixed-ABI preview wrote a destination'
    )
    run python3 - "$bootstrap/kernelcli" <<'PY'
import datetime
import subprocess
import sys
import time

cli = sys.argv[1]
before = int(time.time())
stamp = subprocess.check_output([cli, '-c', 'System.Time | Shell.Copy'], timeout=10)
after = int(time.time())
if not stamp.endswith(b'\r\n'):
    raise SystemExit(f'System.Time has no A2 line ending: {stamp!r}')
date = datetime.datetime.strptime(stamp[:-2].decode('ascii'), '%d.%m.%Y %H:%M:%S')
if not before <= date.replace(tzinfo=datetime.timezone.utc).timestamp() <= after:
    raise SystemExit(f'System.Time is not current UTC: {stamp!r}')
start = time.monotonic()
output = subprocess.check_output([cli, 'System.DoCommands', 'System.Wait 80~System.Show done~'], timeout=10)
if output != b'done' or time.monotonic() - start < 0.075:
    raise SystemExit(f'System.Wait did not delay the recipe: {output!r}')
PY
    (
        cli="$bootstrap/kernelcli"
        mkdir "$tmp/legacy recipes"
        cd "$tmp/legacy recipes"
        recipe='System.Show <html>  | literal & punctuation~ System.Show; done~ System.Ln~ (* ~ (* nested *) *) ~ System.Show should-not-run~'
        run "$runner" System.DoCommands "$recipe"
        cp "$tmp/output" hosted
        run "$cli" System.DoCommands "$recipe"
        cmp hosted "$tmp/output" || fail 'legacy System.DoCommands differs from the hosted recipe'
        printf 'System.Show "quoted <body>"~ System.Ln~' > 'inner recipe.Tool'
        {
            printf '#!/unused\r\n'
            printf '%s\r\n' '(* note ~ (* nested ~ *) *)' 'System.DoFile "inner recipe.Tool"~'
            printf '%s\n' 'System.Show final  line~ System.Ln'
        } > 'outer recipe.Tool'
        run "$runner" System.DoFile '"outer recipe.Tool"'
        cp "$tmp/output" hosted
        run "$cli" System.DoFile 'outer recipe.Tool'
        cmp hosted "$tmp/output" || fail 'legacy System.DoFile differs from the hosted recipe'
        printf 'alias execute=System.DoFile\nexecute "outer recipe.Tool" > "recipe output"\nSystem.Show afterwards\n' > shell.Tool
        run "$cli" Shell.Source shell.Tool
        cmp hosted 'recipe output' || fail 'legacy recipe redirection did not cover nested commands'
        printf ' afterwards' > expected
        cmp expected "$tmp/output" || fail 'legacy recipe did not restore output'
        printf 'alias execute=System.DoFile\nexecute "outer recipe.Tool" | Shell.Copy\n' > bad-pipeline.Tool
        if "$cli" Shell.Source bad-pipeline.Tool > "$tmp/output" 2>&1; then fail 'piped a legacy recipe alias'; fi
        contains 'session commands cannot be piped or backgrounded'
        cat > LegacyBuilt.Mod <<'MODULE'
MODULE LegacyBuilt;
PROCEDURE Run*;
END Run;
END LegacyBuilt.
MODULE
        run "$cli" System.DoCommands 'Compiler.Compile LegacyBuilt.Mod~ LegacyBuilt.Run~'
        contains 'LegacyBuilt done.'
        reject "$cli" System.DoCommands 'Compiler.Compile no-such-source.Mod~ System.Show should-not-run~'
        if grep -Fq 'should-not-run' "$tmp/output"; then fail 'legacy recipe continued after failed compile'; fi
        printf 'System.Show broken (* unclosed comment' > broken.Tool
        if "$cli" System.DoFile broken.Tool > "$tmp/output" 2>&1; then fail 'accepted malformed recipe'; fi
        contains 'malformed or overlong recipe command'
    )
    (
        cli="$bootstrap/kernelcli"
        mkdir -p "$tmp/native-grep/obj/amd64"
        cd "$tmp/native-grep"
        printf 'Alpha\r\nbeta\nALPHA\romega' > 'grep input.txt'
        printf 'Shell.Copy < "grep input.txt" | grep.Word -i alpha | grep.Regex -vn "^ALPHA$"\n' > grep.Tool
        run "$runner" < grep.Tool
        cp "$tmp/output" hosted
        cp "$bootstrap/obj/amd64/grep.Obj" "$bootstrap/obj/amd64/regex.Obj" obj/amd64/
        run env PATH= "$cli" < grep.Tool
        cmp hosted "$tmp/output" || fail 'hosted and native grep pipeline outputs differ'
        run "$cli" grep.Word -n beta 'grep input.txt'
        printf 'grep input.txt:2:beta\n' > expected
        cmp expected "$tmp/output" || fail 'native grep direct operand or line number differs'
        cp 'grep input.txt' 'grep other.txt'
        mkdir 'grep empty.txt'
        run env PWD=/a/stale/directory "$cli" grep.Regex -ln '^beta$' 'grep ?????.txt'
        sort "$tmp/output" > actual
        printf '%s/grep input.txt\n%s/grep other.txt\n' "$PWD" "$PWD" > expected
        cmp expected actual || fail 'grep glob did not preserve paths or skip directories'
        run "$cli" grep.Word '' < 'grep input.txt'
        printf 'Alpha\nbeta\nALPHA\nomega\n' > expected
        cmp expected "$tmp/output" || fail 'native grep lost an empty argument or text line'
        awk 'BEGIN { for (i=0;i<20000;i++) printf "x"; printf "needle\n" }' > long.txt
        run "$cli" grep.Word needle long.txt
        { printf 'long.txt:'; cat long.txt; } > expected
        cmp expected "$tmp/output" || fail 'native grep truncated a long regular file line'
        reject "$cli" grep.Word missing < 'grep input.txt'
        [ ! -s "$tmp/output" ] || fail 'native grep printed a diagnostic for no match'
        reject "$cli" grep.Word beta 'missing*.txt'
        contains 'grep: no files matched'
        reject "$cli" grep.Word beta 'grep empty.txt'
        contains 'grep: is a directory'
        mkfifo grep.fifo
        reject "$cli" grep.Word beta grep.fifo
        contains 'grep: cannot open'
        reject "$cli" grep.Regex '[' < 'grep input.txt'
        contains 'grep: invalid pattern'
        run "$cli" grep
        contains grep.Word
        contains grep.Regex
    )
    (
        cli="$bootstrap/kernelcli"
        mkdir -p "$tmp/context-project/obj/amd64" "$tmp/context-obj-only/obj/amd64"
        cd "$tmp/context-project"
        cp "$bootstrap"/obj/amd64/*.Sym obj/amd64/
        run "$cli" Compiler.Compile "$distribution/tests/kernel/ContextCommand.Mod" \
            "$distribution/examples/Hello.Mod" "$distribution/tests/kernel/LoadedActivity.Mod" \
            "$distribution/tests/kernel/LoadedMonitor.Mod"
        cp obj/amd64/*.Obj "$tmp/context-obj-only/obj/amd64/"
        cd "$tmp/context-obj-only"
        run "$cli" ContextCommand
        printf 'ContextCommand.Error\nContextCommand.Filter\nContextCommand.NoMatch\n' > expected
        sort "$tmp/output" > actual
        cmp expected actual || fail 'wrong Commands.Context discovery results'
        printf 'input\000with NUL\n' > input
        run "$cli" ContextCommand.Filter 'two words' '' 'x|y' < input
        { printf '[two words][][x|y]\n'; cat input; } > expected
        cmp expected "$tmp/output" || fail 'Commands.Context lost an argument or input byte'
        printf 'Shell.Copy < input | ContextCommand.Filter "two words" "" "x|y" | Shell.Copy > forwarded\n' > streams.Tool
        run "$cli" Shell.Source streams.Tool
        cmp expected forwarded || fail 'Commands.Context did not use redirected pipeline streams'
        reject "$cli" ContextCommand.Wrong
        contains 'expected an exported command'
        reject "$cli" ContextCommand.NoMatch
        [ ! -s "$tmp/output" ] || fail 'Commands.NoMatch printed an error'
        reject "$cli" ContextCommand.Error
        contains 'context error'
        contains 'Command not successful'
        run "$cli" Hello
        printf 'Hello.Run\n' > expected
        cmp expected "$tmp/output" || fail 'active command listing ran an initializer or missed Hello.Run'
        run "$cli" Hello.Run
        contains 'Hello from an Active Oberon CLI object!'
        run "$cli" KernelObjects.Inspect --sections < obj/amd64/LoadedActivity.Obj
        contains 'references 0x9ae914d2461b8343 KernelInstances.Activate'
        run python3 - "$cli" <<'PY'
import select
import subprocess
import sys

process = subprocess.Popen([sys.argv[1], 'LoadedActivity.Run', 'entry only'], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
try:
    ready, _, _ = select.select([process.stdout], [], [], 10)
    if not ready or process.stdout.readline() != b'command released worker\n':
        raise SystemExit('loaded initializer worker was not released')
    # The command does not join. Its nested worker needs a byte before it can
    # finish, and leaves output buffered for the invoker to flush after joining.
    rest, _ = process.communicate(b'Q', timeout=10)
    if process.returncode != 0 or rest != b'child read Q\n':
        raise SystemExit(f'worker did not drain before unload: {process.returncode}, {rest!r}')
finally:
    if process.poll() is None:
        process.kill()
        process.wait()
PY
        reject "$cli" LoadedActivity.Run < /dev/null
        contains 'Command not successful'
        run "$cli" KernelObjects.Inspect --sections < obj/amd64/LoadedMonitor.Obj
        contains 'references 0x7453e584ac1cfe94 KernelMonitors.WaitUntil'
        run timeout 10 "$cli" LoadedMonitor.Run
        contains 'loaded module monitor OK'
    )
    (
        install="$tmp/relocated native tools"
        project="$tmp/relocated project"
        mkdir -p "$install/bin/amd64" "$install/obj/amd64" "$project"
        cp "$bootstrap/kernelcc" "$bootstrap/kernelld" "$bootstrap/kernelcli" "$install/bin/amd64/"
        cp "$bootstrap"/obj/amd64/* "$install/obj/amd64/"
        cp "$symbols"/obj/amd64/DeepTypes.* "$install/obj/amd64/"
        ln -s "$install/bin/amd64/kernelcli" "$tmp/native-link"
        cd "$project"
        run env PATH= "$tmp/native-link" System.ShowFile Commands.Sym
        cmp "$install/obj/amd64/Commands.Sym" "$tmp/output" || fail 'System.ShowFile did not find the installed symbols'
        run env PATH= "$tmp/native-link" -c 'System.ShowFile Commands.Sym | grep.Word PROCEDURE'
        grep -F PROCEDURE "$install/obj/amd64/Commands.Sym" | tr -d '\r' > expected
        cmp expected "$tmp/output" || fail 'installed ShowFile and grep pipeline differs'
        reject "$tmp/native-link" System.ShowFile ./Commands.Sym
        contains 'cannot open file'
        mkdir -p obj/amd64
        printf 'project object directory\n' > obj/amd64/Commands.Sym
        run "$tmp/native-link" System.ShowFile Commands.Sym
        cmp obj/amd64/Commands.Sym "$tmp/output" || fail 'installed file shadowed project obj/amd64'
        printf 'working directory\n' > Commands.Sym
        run "$tmp/native-link" System.ShowFile Commands.Sym
        cmp Commands.Sym "$tmp/output" || fail 'project obj/amd64 shadowed working directory'
        rm Commands.Sym obj/amd64/Commands.Sym
        ln -s no-such-file Commands.Sym
        reject "$tmp/native-link" System.ShowFile Commands.Sym
        contains 'cannot open file'
        rm Commands.Sym
        cat > 'relocated command.Mod' <<'MODULE'
MODULE Relocated;
IMPORT DeepTypes, KernelIO;
PROCEDURE Run*;
VAR base: DeepTypes.Base; status: SIGNED64;
BEGIN
    base := DeepTypes.Make();
    IF (base IS DeepTypes.Leaf) & (base.Value() = 42) THEN
        status := KernelIO.WriteLine(1,'installed dependency OK')
    END
END Run;
END Relocated.
MODULE
        run env PATH= "$tmp/native-link" Compiler.Compile 'relocated command.Mod'
        [ -s obj/amd64/Relocated.Obj ] && [ -s obj/amd64/Relocated.Sym ] || fail 'relocated compile did not write project outputs'
        [ ! -e "$install/obj/amd64/Relocated.Obj" ] && [ ! -e obj/amd64/DeepTypes.Sym ] || fail 'relocated compile changed the installed inputs'
        run env PATH= "$tmp/native-link" Relocated.Run
        contains 'installed dependency OK'
        mkdir 'alternate output'
        run env PATH= "$install/bin/amd64/kernelcc" '--destPath=alternate output/' 'relocated command.Mod'
        cmp 'alternate output/Relocated.Sym' obj/amd64/Relocated.Sym || fail 'kernelcc did not find installed symbols with an explicit destination'
        run env PATH= "$tmp/native-link" Linker.Link --executable '--fileName=relinked install' KernelArguments KernelInstances KernelCLI
        cmp 'relinked install' "$bootstrap/kernelcli" || fail 'linking through installed objects changed the image'
        run env PATH= "$install/bin/amd64/kernelld" 'linked standalone' KernelArguments KernelInstances KernelCLI
        cmp 'relinked install' 'linked standalone' || fail 'kernelld did not find installed modules'
        reject "$tmp/native-link" Linker.Link --path=obj/amd64/ '--fileName=relinked install' KernelArguments KernelInstances KernelCLI
        contains 'cannot open object'
        ln -s missing-symbols obj/amd64/DeepTypes.Sym
        reject "$tmp/native-link" Compiler.Compile 'relocated command.Mod'
        contains 'could not import DeepTypes'
        cmp 'alternate output/Relocated.Sym' obj/amd64/Relocated.Sym || fail 'failed shadowed compile replaced project symbols'
        printf 'not an object\n' > obj/amd64/KernelCLI.Obj
        reject "$tmp/native-link" Linker.Link --executable '--fileName=relinked install' KernelArguments KernelInstances KernelCLI
        contains 'expected FoxOFB v8'
        cmp 'relinked install' "$bootstrap/kernelcli" || fail 'failed shadowed link replaced the image'
    )
    (
        cli="$bootstrap/kernelcli"
        mkdir -p "$tmp/wide-project/obj/amd64"
        cd "$tmp/wide-project"
        run env LC_ALL=C readelf -lWd "$cli"
        if grep -Eq 'INTERP|DYNAMIC|NEEDED' "$tmp/output"; then fail 'wide kernelcli needs dynamic loading'; fi
        cp "$bootstrap/obj/amd64/KernelIO.Sym" "$bootstrap/obj/amd64/LinuxAMD64Syscalls.Sym" obj/amd64/
        cp "$distribution/tests/kernel/DeepTypes.Mod" 'deep source.Mod'
        cat > 'wide command.Mod' <<'MODULE'
MODULE WideCommand;
IMPORT DeepTypes, KernelIO;
PROCEDURE Run*;
VAR base: DeepTypes.Base; status: SIGNED64;
BEGIN
    base := DeepTypes.Make();
    IF (base IS DeepTypes.Leaf) & (base.Value() = 42) THEN
        status := KernelIO.WriteLine(1,'wide command OK')
    END
END Run;
VAR status: SIGNED64;
BEGIN status := KernelIO.WriteLine(1,'wide command initialized') END WideCommand.
MODULE
        cat > build-and-run.Tool <<'TOOL'
Compiler.Compile "deep source.Mod" "wide command.Mod" > "compile log"
WideCommand
WideCommand.Run
TOOL
        run env PATH= "$cli" Shell.Source build-and-run.Tool
        printf 'WideCommand.Run\nwide command initialized\nwide command OK\n' > expected
        cmp expected "$tmp/output" || fail 'wide shell did not compile, list and run the command in one script'
        grep -Fq 'WideCommand done.' 'compile log' || fail 'wide shell did not redirect compiler output'
        run "$cli" Compiler
        contains 'Compiler.Compile'
        run "$cli" Linker
        contains 'Linker.Link'
        run "$cli" Linker.Link -p=Linux64 --fileFormat=ELF64 "--path=$bootstrap/obj/amd64" \
            --executable '--fileName=relinked shell' KernelArguments KernelInstances KernelCLI
        contains 'Link successful. Written files: relinked shell'
        cmp 'relinked shell' "$cli" || fail 'Linker.Link and kernelld emitted different ELFs'
        run './relinked shell' Compiler
        contains 'Compiler.Compile'
        reject "$cli" Linker.Link --fileFormat=Raw '--fileName=relinked shell' KernelCLI
        contains 'unsupported option'
        reject "$cli" Linker.Link '--fileName=relinked shell' Missing
        contains 'cannot open object'
        cmp 'relinked shell' "$cli" || fail 'failed Linker.Link changed the executable'
        mkdir 'hosted map' 'native map'
        (
            cd 'hosted map'
            run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 "--path=\"$bootstrap/obj/amd64/\"" \
                --displacement=018000000H --executable '--fileName="linked program"' \
                '--logFileName="linked program.map"' LinuxAMD64Syscalls KernelMain KernelStart
        )
        (
            cd 'native map'
            run "$cli" Linker.Link -p=Linux64 --fileFormat=ELF64 "--path=$bootstrap/obj/amd64" \
                --displacement=0x18000000 --executable '--fileName=linked program' \
                '--logFileName=linked program.map' LinuxAMD64Syscalls KernelMain KernelStart
            contains 'Link successful. Written files: linked program, linked program.map'
            cmp 'linked program' '../hosted map/linked program' || fail 'native ELF differs at custom displacement'
            cmp 'linked program.map' '../hosted map/linked program.map' || fail 'native map differs from hosted map'
            run './linked program'
            contains 'aoe on the Linux kernel'
            reject "$cli" Linker.Link --displacement=018000001H '--fileName=linked program' '--logFileName=linked program.map' KernelStart
            contains 'page-aligned positive image base'
            reject "$cli" Linker.Link --displacement=2147483648 '--fileName=linked program' '--logFileName=linked program.map' KernelStart
            contains 'invalid ELF64 displacement'
            reject "$cli" Linker.Link '--fileName=linked program' '--logFileName=linked program.map' Missing
            contains 'cannot open object'
            ln -s . 'same directory'
            reject "$cli" Linker.Link "--path=$bootstrap/obj/amd64" '--fileName=linked program' \
                '--logFileName=same directory/linked program' LinuxAMD64Syscalls KernelMain KernelStart
            contains 'same destination'
            mkdir blocked
            reject "$cli" Linker.Link "--path=$bootstrap/obj/amd64" '--fileName=linked program' \
                --logFileName=blocked LinuxAMD64Syscalls KernelMain KernelStart
            contains 'cannot prepare link map'
            reject "$cli" Linker.Link "--path=$bootstrap/obj/amd64" --fileName=blocked \
                '--logFileName=linked program.map' LinuxAMD64Syscalls KernelMain KernelStart
            contains 'cannot prepare output'
            cmp 'linked program' '../hosted map/linked program' || fail 'failed link replaced the executable'
            cmp 'linked program.map' '../hosted map/linked program.map' || fail 'failed link replaced the map'
            [ -z "$(find . -name '.aoe-output-*' -print)" ] || fail 'failed link left staged files'
        )
        (
            cd 'hosted map'
            run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 "--path=\"$bootstrap/obj/amd64/\"" \
                --useAll --strict --fileName=all --executable KernelStart
            run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 "--path=\"$bootstrap/obj/amd64/\"" \
                '--linkRoot="KernelStart.@KernelABI"' --fileName=selected --executable KernelStart
        )
        (
            cd 'native map'
            run "$cli" Linker.Link "--path=$bootstrap/obj/amd64" -as --fileName=all --logFileName=all.log --executable KernelStart
            run "$cli" Linker.Link "--path=$bootstrap/obj/amd64" --linkRoot=KernelStart.@KernelABI \
                --fileName=selected --logFileName=selected.log --executable KernelStart
            for name in all selected; do
                cmp "$name" "../hosted map/$name" || fail "native $name selection emitted a different ELF"
                cmp "$name.log" "../hosted map/$name.log" || fail "native $name selection emitted a different map"
                run "./$name"
                contains 'aoe on the Linux kernel'
            done
            grep -Fq 'data KernelStart.@KernelABI.linux-amd64-v2' selected.log || fail 'explicit section prefix was not retained'
            grep -Fq 'KernelMain.@KernelABI.linux-amd64-v2:unused' selected.log || fail 'section prefix kept a nonmatching section'
            grep -Fq 'data KernelMain.@KernelABI.linux-amd64-v2' all.log || fail '--useAll did not retain an unused section'
        )
        mkdir -p 'strict project/obj/amd64'
        (
            cd 'strict project'
            ln -s "$bootstrap"/obj/amd64/*.Obj obj/amd64/
            cp "$bootstrap/obj/amd64/LinuxAMD64Syscalls.Sym" obj/amd64/
            run "$cli" Compiler.Compile "$distribution/tests/kernel/LinkSelection.Mod"
            run "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ \
                --strict --fileName=strict --executable KernelInstances LinkSelection
            run "$cli" Linker.Link -s --fileName=native --executable KernelInstances LinkSelection
            cmp native strict || fail 'strict ELF differs from hosted output'
            run ./native
            reject "$rebuilt" Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ \
                --strict --fileName=strict --executable LinkSelection KernelInstances
            contains 'KernelInstances.NewObject in LinkSelection.@CodeSections: error: unresolved'
            reject "$cli" Linker.Link --strict --fileName=native --executable LinkSelection KernelInstances
            contains 'KernelInstances.NewObject in LinkSelection.@CodeSections: error: unresolved'
            cmp native strict || fail 'strict failure replaced a previous ELF'
            run "$cli" Linker.Link --fileName=late --executable LinkSelection KernelInstances
            run ./late
        )
        reject "$tmp/static/kernel/amd64/kernelcli" WideCommand.Run
        contains 'incompatible kernel ABI marker'
        if grep -Fq 'wide command initialized' "$tmp/output"; then fail 'v1 shell initialized a v2 module'; fi
        cat > NarrowCommand.Mod <<'MODULE'
MODULE NarrowCommand;
IMPORT KernelIO;
PROCEDURE Run*;
END Run;
VAR status: SIGNED64;
BEGIN status := KernelIO.WriteLine(1,'narrow command initialized') END NarrowCommand.
MODULE
        run "$cli" Compiler.Compile -p=KernelAMD64 NarrowCommand.Mod
        reject "$cli" NarrowCommand.Run
        contains 'incompatible kernel ABI marker'
        if grep -Fq 'narrow command initialized' "$tmp/output"; then fail 'v2 shell initialized a v1 module'; fi
    )
    cp "$tmp/static/kernel/amd64/obj/amd64/KernelArguments.Obj" obj/amd64/KernelArguments.Obj
    reject ./kernelld mixed KernelArguments KernelInstances Builtins FoxParserProbe
    contains 'mixed kernel ABI markers'
    [ ! -e mixed ] || fail 'mixed kernel ABI link published an output'
)
echo 'PASS: wide kernel type guards, virtual dispatch, UTC dates and native Fox parsing'
echo 'PASS: native Fox semantic checking, textual symbol export and import, and type errors'
echo 'PASS: freestanding Fox AMD64 output matches hosted output; a wide shell alone rebuilds the native tools byte for byte'
echo 'PASS: wide kernel shell compiles, lists, and runs its own modules, and rejects the other ABI'
echo 'PASS: wide kernel shell relinks itself through Linker.Link and preserves failed outputs'
echo 'PASS: native link maps and custom ELF64 displacement match hosted output and reject colliding paths'
echo 'PASS: native ELF64 section selection and strict root ordering match the hosted linker'
echo 'PASS: binary-only Commands.Context dispatch, decoded arguments, pipeline streams and exit status'
echo 'PASS: unchanged active Hello and nested workers from loaded initializers drain before unload'
echo 'PASS: module-level EXCLUSIVE and AWAIT in a binary-only loaded command'
echo 'PASS: loadable native grep matches hosted pipelines and searches files and globs without libc'
echo 'PASS: native System.DoFile and System.DoCommands run legacy tilde recipes without reinterpreting their operators'
echo 'PASS: native System.Time and System.Wait use the realtime and monotonic kernel clocks'
echo 'PASS: relocated native tools find installed objects and symbols, with project overrides'
echo 'PASS: opt-in preview stages native aoe and hosted aoec separately, and rejects mixed objects'
echo 'PASS: relocated preview aoe reproduces the bare bootstrap artifacts with PATH empty'
echo 'PASS: mapped modules initialize once, share state across checked commands, and withdraw roots on close'
echo 'PASS: retained images share initialized imports and workers, and reject incompatible fingerprints'
echo 'PASS: opt-in foreground module retention shares shell state without changing pipelines or background jobs'
echo 'PASS: native System module inspection reports retained modules and commands, including in forked stages'
echo 'PASS: native System.Load initializes commandless modules once and requires the original retained shell'
cd "$tmp/selfhost"
# Machine embeds the build date: compare two fresh generations, not a binary
# checked in on an earlier day. The source compiler also updates symbol syntax.
mkdir "$tmp/generation1"
cp bin/amd64/aoe "$tmp/generation1/aoe"
cp -R obj/amd64 "$tmp/generation1/modules"
run ./bin/amd64/aoe < build.Tool
contains 'Link successful'
cmp bin/amd64/aoe "$tmp/generation1/aoe" || fail 'self-hosted executables differ'
for file in obj/amd64/*; do
    cmp "$file" "$tmp/generation1/modules/${file##*/}" || fail "self-hosted module differs: ${file##*/}"
done
echo 'PASS: two self-hosted generations have identical runners, object files and symbol files'
printf 'MODULE Trace; BEGIN notDeclared := 1 END Trace.\n' > source/Trace.Mod
reject ./bin/amd64/aoe < build.Tool
cmp bin/amd64/aoe "$tmp/generation1/aoe" || fail 'failed compilation still relinks the runner'
echo 'PASS: failed builds stop before linking'
