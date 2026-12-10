# Linux kernel-only runtime: starting points

The goal is a Linux amd64 aoe executable that runs without a C library or ELF
interpreter, while retaining the current libc/pthread implementation as a legacy
build. The wide freestanding shell includes the compiler and ELF64 linker;
standalone entry points are also available. The shipped `aoe` is still hosted.
Linux remains the host kernel for this target;
a hardware-native runtime and device drivers are separate future work.

## Hosted runner dependencies

* `source/Linux.Glue.Mod` builds an ELF image requesting the Linux dynamic
  interpreter and `libdl`, then uses dynamic symbol lookup for startup.
* `source/Linux.Unix.Mod` resolves libc and pthread functions. Its thread API
  includes creation, thread-local keys, mutexes, condition variables, sleep,
  cancellation, and signal-based suspension and resumption.
* `source/Unix.Objects.Mod` uses that API for active objects, EXCLUSIVE and
  AWAIT. It also suspends threads and captures their contexts for runtime
  operations including garbage collection. A replacement must preserve these
  semantics, not merely create threads.
* The rest of the runtime still depends on Unix services: memory allocation,
  file and directory operations, clocks, signals and traps, standard I/O and
  process startup. `source/Shell.Mod` additionally resolves terminal functions
  from libc and uses libc directory enumeration for completion.

The current binary's `readelf -l -d bin/amd64/aoe` shows both a requested
interpreter and a `libdl.so.2` dependency. Removing that dependency alone does
not remove the later runtime `dlopen` calls.

## Suggested increments

1. Specify and test the thread/runtime contract independently of the backend:
   active-object startup and exit, EXCLUSIVE, AWAIT, wakeups, thread-local
   process identity, traps, thread suspension and garbage collection under
   contention. Keep running the existing shell and self-hosting tests.
2. Build an opt-in Linux amd64 syscall/ELF startup experiment alongside the
   existing backend. It must start and exit with no interpreter or shared
   libraries, and exercise direct syscalls before integrating with aoe.
3. Implement and stress-test kernel-backed thread and synchronization primitives,
   including stack ownership, thread exit and safe reclamation. Linux clone and
   futexes are candidates; signal delivery, GC suspension, memory ordering,
   cancellation and thread-local storage require explicit designs and tests.
4. Replace remaining libc services in the opt-in target, integrate the shell,
   dynamic Oberon module loader, compiler and linker, then self-host. Keep the
   existing backend selectable until the new one reaches parity.

`tests/ActiveObjectContract.Mod` currently checks concurrent startup, monitor
exclusion, AWAIT wakeups, and live worker-stack references across forced garbage
collections while the workers are waiting. `tests/ActiveObjectGCRunning.Mod`
also checks live references during repeated collections with active workers.
These tests do not cover every scheduling interleaving, thread cancellation,
traps or all shutdown paths.

Acceptance requires more than a successful link: inspect ELF program headers and
dynamic dependencies, run with no userspace loader or libc available, exercise
active objects and collection under load, test pipelines and the shell, and run
the self-hosting suite. `/proc` is currently used to find the executable and
must either be documented as a requirement or replaced for a stricter target.

`source/LinuxAMD64Syscalls.Mod` is an initial, opt-in raw syscall ABI experiment.
The tests compile and load it in the existing libc-backed runner, checking raw
errors and a six-argument file mapping. It is not linked into the default
runner, does not implement threads or standalone startup, and does not establish
that aoe can run without libc. The 32-bit x86 `src/cli/x86/Linux0.Mod` in
polpo is a useful reference for the breadth of kernel services, but uses a
different syscall ABI and Oberon-2 compiler. aoe retains A2's object format and
its `.Obj`/`.Sym` filenames and separate object directory.

## Building the first standalone target

```sh
cd kernel/amd64
../../aoe < build.Tool
./kernelhello              # aoe on the Linux kernel
readelf -lWd kernelhello   # no interpreter or dynamic section
```

Fox's existing `--metaData=simple` omits the full module-loading and reflection
metadata that normally refers to `Heaps.ProtRecBlockDesc` and `Modules.Module`.
Compile every module for this static target with that option; its A2 `.Obj`
and `.Sym` files belong in the target's own `obj/amd64/`. The hosted compiler
and linker run as build tools. The resulting image contains only the startup,
`KernelMain` and syscall modules and needs only the kernel at execution time.

`KernelStart` calls `KernelMain.Run` and passes the result to Linux `exit`.
The recipe first builds the hosted linker from source so even an older aoe
installation can generate this target. `Linker.Link --fileFormat=ELF64`
uses the first opening procedure as its entry point. It places code and
constants in a read/execute segment, mutable globals on separate read/write
pages, and requests a non-executable stack. No end marker or fixed address for
individual globals is needed. This writer targets page-aligned Linux amd64
images with byte-addressed, relocatable A2 sections.
This target exercises standalone startup; it has no heap, collector, module
loader or active-object scheduler yet.

`KernelStacks.Allocate` maps a private range for a downward-growing amd64
stack. `[bottom, top)` is writable and non-executable; the 4 KiB immediately
below `bottom` is inaccessible. The caller owns the descriptor and must not
release it until the kernel thread has exited. `tests/kernel/StackProbe.Mod`
exercises this allocator in a separate static executable, including the guard
boundary and unmapping. The probe runs on its original Linux startup stack.

`KernelThreads.Start` runs a freestanding Oberon procedure on a guarded stack
in a Linux thread sharing the caller's address space. Linux writes the thread
ID into the descriptor before `clone` returns to the parent and clears it
during thread exit. `Join` waits on that word with a futex before unmapping
the stack. Keep the descriptor at a stable address, under one owner's control,
from `Start` through `Join`; keep the callback argument alive for that interval
too. Workers use `CLONE_SETTLS` to make that descriptor thread-local via the
amd64 FS base. `CurrentID` returns the Linux thread ID; `CurrentStack` returns
the worker's usable stack bounds, or false and zero bounds on the original
ELF entry thread. `Join` rejects a worker joining itself. As with A2's
`Unix.Objects.CurrentProcess` and `GetStackBottom`, callers need no global
search for the current worker. This backend owns FS and must not run inside
a libc-hosted process. `tests/kernel/ThreadProbe.Mod` checks identity, stack
bounds, self-join rejection, shared results and descriptor reuse. Thread-local
descriptors also form a registry of mapped worker stacks. `VisitStacks` pins
the ranges against concurrent `Join` while visiting them, including exited
workers not yet joined. The visitor must not reenter the registry or inspect
live stack contents. This registry does not suspend workers or capture
registers.

`KernelSignals` installs Linux amd64 `SA_SIGINFO` handlers and directs a
signal to one thread with `tgkill`. The handler can copy the interrupted
general-purpose registers from Linux's context, then return through a
frameless `rt_sigreturn` trampoline. Like the hosted A2 `Linux.Unix`
suspension path, this uses the pre-handler state, not the handler's own
stack pointer. `SignalProbe.Mod` checks a live worker's stack bounds and
register value and verifies that the worker resumes with that value intact.
Signal handling is opt-in; no runtime handler is installed by default.

The entry thread can call `KernelThreads.EnablePause` before creating
workers, reserving `SIGUSR2` for `PauseWorkers`. `PauseWorkers` parks all
active workers before invoking the visitor, then resumes them. The thread
registry lock prevents creation, retirement and unmapping from racing the
snapshot. A worker body must return normally and must not mask `SIGUSR2`.
The visitor can inspect saved registers and stacks but must not allocate,
take locks or wait for paused threads. Pause-enabled workers install a
separate guarded 64 KiB signal stack before `Start` publishes them. `Join`
releases it after Linux confirms exit. `PauseProbe.Mod` checks repeated
snapshots near a normal stack guard and races with worker start and exit.

A2's `Unix.Objects.FindRoots` and `Modules.Module.FindRoots` are the reference
for collection: running processes contribute saved register and stack state,
and published modules contribute globals. The pause API provides snapshots
of other threads, not of the entry thread doing the collection. For the
entry thread, `KernelArguments.EntryStackTop` returns the
original stack pointer captured ahead of the application's opening procedure.
`KernelStaticRoots.Writable` reads the Linux auxiliary vector to locate the
static ELF's writable segment. Neither needs libc or `/proc`. The dynamic
loader publishes an image's writable range in `KernelImageRoots` before the
first initializer and removes it before unmapping. The wide loader joins
scoped active-object workers before removing that range. `Visit` keeps the
listed ranges mapped while visiting, but does not stop writes to them.

Standalone programs linked with `KernelArguments` as their first opening,
and commands loaded by `kernelcli`, can opt in with `KernelCollector.Enable()`
before starting workers, then call `Collect()` on the entry thread. It
returns the number of blocks reclaimed, or a negative error. The collector
pins loaded ranges and locks the heap **before** parking workers, then scans
the entry stack, static and
loaded globals, registered thread descriptors and arguments, and snapshots
of active workers. It sweeps before resuming them. This is conservative:
roots must appear in ordinary Fox stack slots, registers, or aligned words
in the scanned regions. Foreign memory and addresses hidden by native code
are not scanned. No collection is triggered automatically.

`KernelMutexes` supplies a process-local, non-recursive mutex for freestanding
threads. A zeroed mutex is unlocked. Uncontended acquisition and release use
amd64 atomics; contended acquisition marks the mutex before entering the kernel
so the releasing thread knows to wake a waiter. Keep its address stable and
unlock only from the owning thread. `tests/kernel/MutexProbe.Mod` exercises
try-lock and checks a shared counter after joining eight writers.

`KernelNotifications` retains one pending signal for a single receiver. A
signal arriving before `Wait` is consumed without a syscall; repeated signals
coalesce. If the receiver is preparing to sleep, the sender changes the futex
word before waking it, so Linux cannot put it to sleep on a stale value. A
monitor can use this after registering its waiter under the monitor lock: the
notification bridges the gap between unlocking and waiting. The monitor still
owns predicate checks and the choice of which waiter to signal.

`KernelMonitors` provides `Enter`, `WaitUntil` and `Leave` for a zeroed,
non-recursive monitor. The owner can wait on a side-effect-free predicate of
protected state. On leaving or suspending, the owner reserves the monitor for
the first eligible condition waiter, ahead of ordinary entrants. Waiters use
their own stack frames; they must not be cancelled while queued. The predicate
may run on the releasing thread and must neither block nor re-enter the
monitor. `tests/kernel/MonitorProbe.Mod` exercises the explicit procedure API.

With a compiler rebuilt from source, `--metaData=simple --kernelMonitors`
compiles module-level `EXCLUSIVE` and `AWAIT` for this runtime. Each protected
module has its own zeroed monitor. Fox reads its size and alignment from the
target `KernelMonitors.Sym`, emits calls to `Enter` and `Leave`, and passes
the generated condition procedure and its enclosing frame to `WaitUntil`.
Include `KernelMonitors` in the static link list. `LanguageMonitorProbe.Mod`
tests a condition capturing a worker's local variable and monitor release on
return.

The same option supports passive `OBJECT` instances. Compile the allocating
code and the object's methods with the same target options and explicitly
include `KernelInstances` in the static link. `NEW` uses the simple descriptor's
size to allocate a zeroed heap block, with a monitor per receiver and
the type tag in the word preceding its fields. Constructors run normally.
`InstanceProbe.Mod` holds one instance locked while updating another, then
waits on a predicate involving the first receiver and a method parameter.
Mappings live until process exit; this bootstrap allocator has no collector,
disposal or realtime allocation support.

`NEW` also starts one `{ACTIVE}` body per instance on a Linux thread with a
128 KiB guarded stack. The constructor runs before activation. The owner can
call `KernelInstances.Join(worker)` once after `NEW` returns, outside locks
needed by the body. A successful join reclaims the thread stack; it does not
dispose the object. Stack or thread creation failure halts activation rather
than returning an apparently live worker. Priority, SAFE restart semantics and
multiple active bodies in one inheritance chain are unsupported. The static
`ActivityProbe.Mod` imports `ActivityWorkers.Worker` from a separately compiled
module, constructs two `{ACTIVE, EXCLUSIVE}` instances, verifies distinct
thread IDs, exchanges state through `AWAIT`, and joins both.

## Using native A2 streams

After `build.Tool`, run `../../aoe < streams.Tool` from `kernel/amd64` to
compile A2's unchanged `source/Streams.Mod` and `source/RealConversions.Mod`
for `KernelAMD64`. Link `KernelInstances` and `Builtins` for the object and
string operations Fox emits. To run library initializers in a standalone
ELF, let the opening code fall through to the static initializer sequence
and start the program in its module body. `StreamsProbe.Mod` does this with
`KernelArguments` as the first opening. It checks date and real formatting,
binary integer I/O and buffered reads without libc.

`KernelFileStreams.Reader` and `Writer` adapt the seekable reader and writer
contract in A2's `Files.Mod` to `pread64` and `pwrite64`. They borrow a regular
file descriptor, keep independent 64-bit cursors, and leave the shared file
offset alone. Do not use an `O_APPEND` descriptor. `Writer.Update` flushes
the stream buffer to the kernel; it neither closes the file nor guarantees
durability. `LinuxAMD64Files` supplies descriptor open/close and metadata.
`FileStreamsProbe.Mod` exercises a sparse offset above 4 GiB, along with
buffer boundaries, EOF, seek recovery, and write errors.

`KernelFileOutput` implements the temporary-file part of A2's
`UnixFiles.New0`/`Register0` contract. `Begin` opens an exclusive temporary
file in the destination directory. Write through the borrowed descriptor,
flush and check the writer, then call `Commit` to replace the target name or
`Abort` to discard the temporary file. The directory descriptor pins the
destination through working-directory changes. `Commit` atomically replaces
one name; it is not a crash-durability guarantee or a multi-file transaction.

After `streams.Tool`, `../../aoe < linker.Tool` builds the existing A2
`ObjectFile` and `GenericLinker` modules and their dependencies for this
runtime. A small `KernelLog` backend sends their diagnostics to descriptor 2.
The kernel heap supplies Fox's `CopyRecord` and `CopyArray` hooks using
simple-metadata sizes; no write barrier is needed while collection stops all
mutators. `NativeLinkProbe.Mod` feeds ordinary Fox `.Obj` files to the native
generic linker through file streams. It rejects a missing symbol, then links
the complete inputs to byte-identical hosted raw output.

After `linker.Tool`, `../../aoe < ld.Tool` bootstraps the standalone
`kernelld`. It shares the ELF64 encoder in `source/LinuxAMD64ELF.Mod` with
the hosted linker, with distinct `.Obj` names for the two ABIs. The kernel
linker can then rebuild itself from trusted, compiler-produced `.Obj` files:

```sh
./kernelld kernelld-next KernelArguments KernelInstances Builtins KernelLD
cmp kernelld kernelld-next
```

`kernelld OUTPUT MODULE [MODULE ...]` looks in `obj/amd64/`, recursively loads
declared imports, and runs initializers in dependency order in the resulting
ELF. Name modules that supply implicit Fox runtime fixups explicitly if they
are not in the import graph. The linker checks the kernel ABI marker on every
input, rejects mixtures of v1 and v2, and publishes by same-directory rename only after
linking and writing succeed. It does not need `.Sym` files. This is the Linux
amd64 ELF subset, also exposed as `Linker.Link` in the wide shell:

```sh
./kernelcli Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ \
    --executable '--fileName=next shell' KernelArguments KernelInstances KernelCLI
```

The command defaults to ELF64, `obj/amd64/`, image base `08048000H`, and output
`oberon`. `--displacement` accepts a positive page-aligned address within
`SIGNED32` as decimal, Oberon hexadecimal (`018000000H`), or `0x` hexadecimal.
`--logFileName` requests the A2 link map; unlike the hosted command there is
no default map. The map and executable must name distinct destinations,
including when their parent paths are aliases. Both are fully staged before
either rename. The map is renamed first, so a failed final executable rename
can leave the new map alongside the old executable. Without
`--path`, an installed tool also searches its own `obj/amd64/` for missing
modules; an explicit `--path` confines the entire link to that directory. It
accepts `--silent`, and `--executable` enables execute bits. `--useAll` (`-a`)
keeps every section; `--linkRoot=PREFIX` adds matching sections from the loaded
objects to the default entry and initialization roots. `--strict` (`-s`)
resolves references after each named module and its imports, so implicit
runtime providers must appear before the roots that need them. Inputs are module
names, not filenames. Unsupported options (including other output
formats) fail rather than being ignored. Unlike the standalone command,
the shell command prints a success message unless `--silent` is given.

`files.Tool` builds the kernel target's compiler-facing `Files` subset after
`streams.Tool`. `Files.Old` snapshots a regular file into traced memory and
closes the descriptor before returning, so Fox-style readers can outlive
the descriptor without depending on finalizers. Seekable `Files.Reader`
instances have separate cursors; replacing the input path does not change
existing snapshots. `Files.New` and its single seekable writer build output
in memory. `RegisterResult` flushes and atomically publishes it, or returns
a negative error without replacing the old output; the A2 `Register`
signature reports failures as a trap. Abandoned exports hold no open file.
The subset also includes Fox's path and directory helpers. Explicit source
paths are opened as given. For `.Sym` imports, Fox checks the destination
directory first, then the working directory, the project's `obj/amd64/`,
and the installation's `obj/amd64/`. An existing project entry, even a
dangling symlink, is not skipped in favor of the installation. This does not
implement mounted file systems or `AOSPATH`.

`fox.Tool` builds the existing Fox scanner, its basic support module, and
A2 `Options` after `files.Tool` and `linker.Tool`. The kernel variants of
`Commands` and `Debugging` provide stream contexts and raw stack diagnostics,
not the hosted activation or reflection interfaces. The kernel build of
`FoxBasic` uses stream diagnostics without looking for the window manager.
Run the bootstrap recipe in a clean kernel object tree. For later hosted
compiler invocations, expose the kernel `.Sym` files in a separate working
directory without the kernel `.Obj` files, so they cannot shadow the hosted
compiler's own modules. `FoxScannerProbe.Mod` exercises file input, token
values and lexer diagnostics in an ELF built by `kernelld`.

Fox's syntax tree needs more than the three type-tag slots in the original
simple-metadata ABI. The rebuilt hosted compiler's `KernelAMD64Wide` profile
uses sixteen slots and marks each object `linux-amd64-v2`. This moves virtual
method slots, so do not mix the profiles in one image. `kernelld` accepts a
uniform v1 or v2 build. The dynamic command loader accepts only the ABI its
shell was built for. In a separate fresh target tree, run `build.Tool`, `streams.Tool`,
`linker.Tool`, `files.Tool`, `ld.Tool`, and `fox.Tool` with `-p=KernelAMD64`
replaced by `-p=KernelAMD64Wide`, then append `parser.Tool` in the same hosted
compiler session. Keep `.Obj` and `.Sym` files in that tree's `obj/amd64/`.
`parser.Tool` builds the existing Fox syntax tree and parser and uses a UTC
`Clock.Get` backend for A2 dates. The native parser probe checks conditional
source, imports, declarations, error diagnostics, and deep virtual dispatch.
Append `checker.Tool` to build the semantic checker and textual symbol format.
This kernel build uses statically selected formats instead of hosted module
reflection. The checker probe publishes a namespaced `.Sym`, imports it with
an empty cache, resolves an expression using its declarations, and rejects
a syntactically valid module with a type error.

## Building and rebuilding the kernel compiler

Append `backend.Tool` after `checker.Tool` to build the Fox AMD64 backend,
the original `Compiler.Compile` command, and the standalone entry module.
Then, from the wide target tree's `kernel/amd64` directory:

```sh
./kernelld kernelcc KernelArguments KernelInstances Builtins KernelCC
readelf -lWd kernelcc
./kernelcc 'source with spaces.Mod'
```

`kernelcc` defaults to `KernelAMD64Wide` and uses the existing Fox compiler
options, for example `-p=KernelAMD64` to emit v1 objects or `--define=UNIX,AMD64`
for source conditionals. It registers only the Oberon frontend, AMD backend,
and the textual symbol and generic object formats. It does not load compiler
plugins. It reads source and imports with kernel `Files` and produces ordinary
`.Obj` and `.Sym` files in `obj/amd64/`.

To rebuild without the hosted runner, prepare a fresh tree with `source/*.Mod`
and `kernel/amd64/*.{Mod,Tool}` in their usual locations. From the new tree's
`kernel/amd64` directory, run the source checkout's rebuild script with the
previous generation's executable paths:

```sh
sh /path/to/aoe/kernel/amd64/selfhost.sh /path/to/kernelcc /path/to/kernelld
# Or rebuild with only an existing wide shell:
sh /path/to/aoe/kernel/amd64/selfhost.sh --shell /path/to/kernelcli
```

The script uses the kernel compile lines of the same recipes, then builds
`cli.Tool`'s modules with `KernelAMD64Wide` and the `KERNEL_WIDE_SHELL` define.
The standalone mode links a new `kernelld` and uses it to link `kernelcc`
and `kernelcli`. The `--shell` mode instead sends the recipes to one wide
shell, whose `Compiler.Compile` and `Linker.Link` commands build all outputs.
No external compiler or linker runs in that mode. `build.Tool` compiles the
target `Builtins` first so implicit Fox fixups use the local fingerprints
whether the bootstrap is a bare executable or an installed `aoe`.
The wide shell exposes `Compiler.Compile` in scripts, at the prompt, and on
argv. Its loader accepts v2 objects and rejects v1 before initialization. It
binds the resident allocator, object monitor hooks, and scoped worker activation.
The test suite checks hosted
object and symbol parity on a fixture, compares the standalone, bare-shell,
and relocated-preview builds byte for byte, and runs a v2 module from
one shell script. The shipped `aoe` has not switched over.

## Running an active-object CLI filter

From the repository root, using the shipped compiler:

```sh
cd kernel/amd64
../../aoe < build.Tool
../../aoe < copy.Tool
printf 'hello from stdin\n' | ./kernelcopy
./kernelcopy 'file with spaces' > copy.bin
```

`kernelcopy [file|-]` reads stdin by default or for `-`. A file operand is
opened read-only and closed after the copy. `KernelArguments` captures argc
and argv from the initial Linux amd64 stack; link its opening before the
application opening. Arguments retain their original byte boundaries.
`kernelcopy` starts a `KernelStreamCopy.Worker`
and joins it before reporting success or failure. The worker copies binary
data until EOF using a 4 KiB buffer. Linux pipes connect this standalone
program to other executables; aoe's in-process shell pipelines use A2 streams.

For stages running as active objects inside one freestanding process, use
`KernelPipes.Pipe`. `NEW(pipe)` gives one writer and one reader a 4 KiB ring,
matching hosted aoe (`ShellCommands.Prepare`); upstream A2's `Shell` requested
1 KiB. `pipe := KernelPipes.NewSized(8192)` selects a capacity in bytes at
creation (positive `SIGNED32`; check for `NIL`). It need not be a power of two.
Storage is mapped on the first nonempty write and unmapped when the reader
closes or the writer has closed and the ring is empty. Linux maps whole pages,
but backpressure starts at the requested byte count. Leave the default for shell
pipelines unless measurements justify buffering a larger burst. `Write` and
`Read` take a byte array, offset and count; callers advance by the returned
byte count and handle short transfers. `CloseWrite` lets the reader drain all
buffered bytes before EOF. A stage that stops reading calls `CloseRead`, so a
producer waiting for space wakes and receives `BrokenPipe` on a nonempty write.
`tests/kernel/PipeProbe.Mod` shows both endpoint lifetimes.

`kernelwc` uses this ring between two active objects: one reads stdin, and the
other counts LF bytes, whitespace-separated words and total bytes. Whitespace
is ASCII space and bytes 9 through 13; a word can span any number of reads.
Counts are written only after both stages succeed. From `kernel/amd64` after
`../../aoe < build.Tool`:

```sh
../../aoe < wc.Tool
printf 'hello aoe\n' | ./kernelwc    # 1 2 10
```

## Running commands from one executable

From `kernel/amd64`, run `../../aoe < build.Tool` and `../../aoe < cli.Tool`
for the original v1 shell. For the v2 shell with the native compiler, use the
separate clean tree and rebuild script described above.
`kernelcli` links its command procedures into one static executable. Each
invocation selects one by its exact module and procedure name, passes the
remaining argv entries as operands, and returns the command's exit status.
Only `kernelcli` is needed for built-ins. Use `--help` for usage. For example:

```sh
printf 'hello aoe\n' | ./kernelcli KernelWC.Run
./kernelcli KernelCopy.Run 'input file' > output.bin
```

The wide build also produces loadable `grep.Obj` and `regex.Obj`. Keep both
in the project's or installation's `obj/amd64/` directory. They share the
hosted literal and regex matcher; the kernel adapter streams regular files
and enumerates globs using Linux syscalls. For example:

```sh
./kernelcli -c 'Shell.Copy < input.txt | grep.Regex -in "^alpha"'
./kernelcli grep.Word -l alpha 'notes/*.txt'
```

With no arguments, `./kernelcli` opens a `> ` prompt on a terminal. After
compiling the `Echo` example below, type `Ec`, press Tab, type `R` and press
Tab again: the line is now `Echo.Run`. A unique match replaces the command
word at the cursor, preserving operands; multiple matches are displayed.
In operand position, Tab completes paths. A directory gets a trailing slash,
including when reached through a symlink. A filename containing spaces is
quoted; a quoted directory stays open for the next component. Dotfiles appear
when the basename prefix starts with a dot. Up/Down browse the last 64
submitted nonblank lines in this session, skipping consecutive duplicates;
Down past the newest entry restores the draft. Left/right and Home/End move
the cursor, Backspace edits, Ctrl+C cancels the
line and Ctrl+D on an empty line exits. With redirected stdin, commands are
read one line at a time without prompts, stopping on failure.

The editor uses Linux terminal ioctls and restores the original settings
before dispatch. Submitted lines run synchronously in a forked copy of the
runner, so exit reclaims bootstrap allocations between commands. Direct argv
and `-c` invocations still dispatch in the original process. The PTY test in
`tests/prompt.py` exercises the same command-completion keystrokes in hosted
`aoe` and `kernelcli`.

`-c` accepts one command as text while leaving stdin available to the command:

```sh
./kernelcli -c 'KernelCopy.Run "input file"' > output.bin
printf 'hello aoe\n' | ./kernelcli -c 'KernelWC.Run'
./kernelcli -c 'KernelWC.Run < "input file" >> counts.txt'
./kernelcli -c 'KernelCopy.Run < "input file" | KernelWC.Run'
```

Spaces and tabs separate words; single and double quotes preserve literal
bytes, including empty operands. Adjacent quoted and unquoted fragments form
one word. After the command name, `<` selects an input file, `>` creates or
truncates an output file, and `>>` appends. Spaces around the operator are
optional; quoted operators are literal. A command may have one redirection
in each direction. The complete line is parsed before opening either file;
input is opened first. In a prompt or batch, redirections apply only to the
foreground command. The prompt's `exit` and `quit` take no redirections.
Unquoted `|` connects stages with Linux pipes. Only the first
stage can redirect input and only the last can redirect output. All stages
run concurrently in forked copies of the runner, without `exec` or a hosted
shell. The pipeline reports the leftmost failing stage, or zero if all pass.
Tab completes command names again after a pipe. There are no escapes or
substitutions, and unquoted `;` is rejected. A line is limited to 4095
bytes, 16 stages and 64 argv words total, including
the command name. Parse errors return status 2 before running the command.
Direct argv invocation retains Linux argument boundaries without these limits.

A trailing `&` starts a pipeline in the background. Without `<`, its first
stage sees EOF on stdin; it cannot consume prompt or script input. Output
still goes to the inherited descriptors unless redirected. For example, in
the prompt or a batch script:

```text
KernelCopy.Run < "input file" | KernelWC.Run > counts.txt &
wait
KernelCopy.Run counts.txt
```

`wait` (also `Shell.Wait`) takes no operands or redirections. It collects
all jobs since the last wait and returns the first failure in launch order.
The prompt reaps finished workers while idle and retains their status. The
session holds up to 64 jobs between waits. EOF and `exit` also wait for jobs;
`-c` waits before returning even with a trailing `&`. Full terminal job
control (separate process groups, stopping and resuming jobs) is not provided.

Aliases and scripts share state with the shell that runs them:

```text
alias say='Echo.Run "two words"'
say extra
alias
unalias say
Shell.Source "commands with spaces.Tool"
```

Aliases are session-local and complete with Tab in command position. An
alias can add operands and reference another alias, but cannot introduce
operators or replace a session command. The first bare `alias` lists the
definitions; `alias name` or `unalias name` removes one. `Shell.Source`
(also `source`) accepts one filename. It can also be called directly as
`./kernelcli Shell.Source file.Tool`. The script reads its own file, not
stdin. Blank lines and lines beginning with `#` after whitespace are ignored.
Nested scripts share jobs and aliases; a failure stops that script, and
`exit` inside a script returns to its caller. Script nesting is limited to 16.

For legacy A2 recipes, the wide shell also supports `System.DoFile file.Tool`
and `System.DoCommands 'System.Show hello~ System.Ln~'`. Tildes separate
commands; an empty segment ends the recipe. A leading `#` line and nested
`(* ... *)` comments are ignored. Shell operators inside the recipe are
ordinary text, so `System.Show <html>~` prints `<html>`. Redirection on the
outer recipe command still applies to all of its output. These two commands
can be alias targets but cannot be piped or backgrounded. Use `Shell.Source`
instead for line-based scripts with pipes or per-command redirections.

At startup, `kernelcli` reads a local `Shell.Alias` if present. `loadalias`
accepts both `name=command` and `alias name=command` lines. `savealias`
explicitly replaces its destination with the current definitions. Either
command can take a filename, or reuse the last successful load/save path.
Their qualified forms are `Shell.LoadAliases` and `Shell.SaveAliases`.
`--config=file.Tool` (or `--config file.Tool`) sources a script before the
prompt, `-c`, or a direct command. Config errors prevent startup; neither
the config nor the alias file is saved automatically.

`batch` and `Shell.Start` enter a nested shell. `Shell.RunFile file.Tool`
sources a script first, then enters that shell if the script succeeds.
Nested shells share aliases, history and jobs. An inner `exit` returns to
the outer shell. Input and output redirections on the nested shell apply
only inside it, for example `batch < commands.Tool > output.txt`.

Existing scripts can also use `Shell.Copy` to stream stdin to stdout,
`System.ShowFile` to stream a named file, `System.Show` to display the
original argument spelling, and `System.Ln` for a line break. Typed module
commands still receive decoded operands, not shell quotes.
`System.ShowFile` first uses the path as given. Bare filenames also search
project and installation `obj/amd64/`, in that order. An existing local entry
shadows the installed copy, even if it is a dangling symlink. In the wide
build, `System.Time` prints current UTC in A2's `dd.mm.yyyy hh:nn:ss` format,
and `System.Wait milliseconds` sleeps against the monotonic kernel clock.
`Shell.Help`, `Shell.Clear` and `Shell.Version` are available as `help`,
`clear` and `version` at the prompt. These commands do not load the hosted
`Shell` or `System` modules. `kernelcli Shell` and `kernelcli System` list
the available built-ins even without their `.Obj` files; completion uses
the same inventory.

## Moving from static dispatch to loadable modules

After building `cli.Tool`, inspect a binary A2 object without a `.Sym` file:

```sh
./kernelcli KernelObjects.Inspect < obj/amd64/KernelWC.Obj
```

This reads the `FoxOFB v8.` prefix, local string pool and `offers`/`requires`
lists. By default the inspector stops at the end of the header. With `--sections`
it also streams section names, aliases and relocation targets with the recorded
64-bit fingerprints. For example, inspect `KernelCopy.Obj` to see the generated
reference to `KernelInstances.Activate`. The reader checks byte-addressed segment
and patch bounds; it does not resolve symbols or establish machine-code or ABI
compatibility. On malformed sections the command can print a prefix of the list
before returning failure. Its header limits are 2048 pool entries,
32 KiB of pool strings and 256 names per list. A `.Sym` also lists imports and
is useful for compiling dependents. Neither list substitutes for resolving the
actual section references and checking their fingerprints. For instance,
`KernelStreamCopy.Obj` declares `KernelIO` as its requirement, but building an
active object also needs compiler-generated runtime calls.

`KernelObjects.Check` takes explicit paths to a set of objects and checks the
references from **all** their sections against section and alias definitions:

```sh
./kernelcli KernelObjects.Check --kernel-abi obj/amd64/KernelIO.Obj obj/amd64/LinuxAMD64Syscalls.Obj
```

Success is silent (status 0). File order does not matter. Names match by
segment and a nonzero reference fingerprint must equal the definition's
fingerprint; a zero reference checks the name only. Missing or duplicate
definitions and incompatible references fail. The per-invocation table has
2048 slots and 64 KiB of name storage.

The `KernelAMD64` compiler profile selects Fox's AMD 64-bit backend, simple
metadata and the kernel object/monitor convention. It adds an empty const
section named `Module.@KernelABI.linux-amd64-v1` to the existing v8 format.
`KernelAMD64Wide` emits `Module.@KernelABI.linux-amd64-v2` instead.
The `--kernel-abi` check requires exactly one matching section in **each**
single-module input. Untagged objects remain available for plain symbol
inspection. The marker declares the compiler's target contract; it is not a
signature or a verifier of machine code. Neither mode checks initialization
order, applies relocations, searches for dependencies or runs modules.

`KernelObjects.Relocate` goes one step further: it writes a raw, relocated
image to stdout, after checking every input's kernel ABI and the complete
symbol table. Example after building the runtime and `cli.Tool`:

```sh
./kernelcli KernelObjects.Relocate obj/amd64/LinuxAMD64Syscalls.Obj obj/amd64/KernelIO.Obj > io.bin
```

The diagnostic image uses the hosted raw linker's base (`08048000H`) and
section priority order, with input order breaking ties. Pass dependencies
first to compare it with a hosted `Linker.Link -p=Linux64 --useAll` build.
Forward references are also supported. The current limits are 256 KiB of
image including alignment, 2048 symbol slots and 4096 patch sites. Supported
patches are unscaled, single little-endian fields (8, 16, 32 or 64 bits) at
bit offset zero in relocatable byte-addressed sections. This produces data,
not an ELF executable; it does not map the image, initialize modules or run
their code.

### Calling the first dynamically loaded procedure

From `kernel/amd64`, after `../../aoe < build.Tool` and `../../aoe < cli.Tool`:

```sh
../../aoe Compiler.Compile -p=KernelAMD64 ../../examples/plugin/Measure.Mod
../../aoe Compiler.Compile -p=KernelAMD64 ../../examples/plugin/KernelPlugin.Mod
./kernelcli KernelObjects.Run obj/amd64/KernelPlugin.Obj
echo $?   # 42, returned by the plugin
```

Pass `Run` one **trusted native module** path to discover declared imports in
the same directory. For this example it opens `Measure.Obj`. Each module is
read once, including shared transitive imports, and its offered name must
match the requested name. Only simple ASCII identifiers or Fox's
`Context-Module` names become filenames;
`SYSTEM` is intrinsic. The discovery limit is 128 modules. For an explicit
set of two or more paths, `Run` checks exactly the supplied files as before.
Use explicit paths for nonresident references absent from `requires`.

The loader resolves their
symbols and checks the Fox fingerprint of `KernelPlugin.Run*(): SIGNED32`.
It reserves low virtual addresses for amd64 absolute32 relocations and patches
for the actual base. Code, constants and mutable data occupy separate pages:
they become RX, R and RW respectively before the call. The status is returned
to Linux after unmapping the image. The plugin shares the runner's process and
must not leave references into the image or start untracked threads.
Module `BEGIN` bodies run once per invocation, after their imports, in
declared import order. The loader checks the complete dependency graph for
cycles and missing modules first. It calls the relocated `@Body` procedure;
the static linker's `@BodyStub` fragment stays on read-only pages. Explicit
lists must include all declared imports except intrinsic `SYSTEM` and resident
modules. Startup and termination sections are unsupported.

In the wide shell, `NEW` can activate an object defined in the loaded image.
The loader tracks activations from initializers, commands, and their workers.
After the command returns it joins every tracked worker, including workers
created during the join, then flushes the command context and unmaps the image.
Workers must return normally; an indefinitely waiting worker keeps the
command from finishing. The loader owns these joins and does not export
`KernelInstances.Join` to loaded modules. `EXCLUSIVE` and `AWAIT` work for
objects and modules. A loaded module's monitor lives in its writable image;
its hooks are bound only after matching the resident fingerprints. Persistent
loaded services are not exposed. The unchanged `examples/Hello.Mod` runs
with this contract.

### Calling the runner's I/O from a plugin

`KernelObjects.Run` treats `KernelIO` and `KernelArguments` as already loaded.
It exposes `KernelIO.WriteLine`, `KernelIO.WriteAll`, `KernelArguments.Item`
and `KernelArguments.CurrentItem`. The CLI also builds and links A2's
`source/AMD64.Builtins.Mod` for `KernelAMD64`, exposing `CompareString` and
`CopyString`. Fox emits references to these procedures for string comparison
and copying even when the object header does not declare a `Builtins` import.
The freestanding `Heaps` module supplies `NewSys`, `NewArray`, and `NewRec`
for raw storage, dynamic arrays, and simple-metadata records.
Like A2's `Machine.ExpandHeap`, it acquires anonymous memory in larger
extents: small blocks share 1 MiB chunks grouped by allocation size, and
large requests get a separate mapping. Object allocation uses the same heap.
The allocator writes Fox's dimension table for arrays and stores a record's
dynamic type tag in the word before its fields so `IS` and `WITH` work on
extended records.
Arrays with traced elements retain their element tag and start with `NIL`
references. The allocator returns `NIL` for realtime requests, size overflow,
and mapping failure.

With an explicit root set, the heap can now mark through aligned words in
live blocks, accept interior pointers, and sweep. Like A2's hosted candidate
scan it checks a candidate against known extents before following it. Unlike
the hosted heap it has no precise pointer maps; non-pointer values can retain
blocks. Dead small blocks are cleared on reuse; dead large mappings are
unmapped. Small chunks stay mapped. `HeapSweepProbe.Mod` exercises this
protocol; normal allocations do not trigger collection or finalization.
The CLI binds loaded calls to `KernelCollector.Enable` and `Collect` to the
same resident collector. No additional `.Obj` or `.Sym` files are needed
at run time for these calls.
The loader checks the exact Fox fingerprint on **each** reference before any
module body runs. A name-only reference, an unlisted resident symbol or an
explicit replacement `KernelIO.Obj` is rejected. `Check` and `Relocate` still
resolve only against their input files.

From `kernel/amd64` after building the CLI, try the hello plugin in place of
the arithmetic example (both implement `KernelPlugin.Run`):

```sh
../../aoe Compiler.Compile -p=KernelAMD64 ../../examples/plugin/hello/KernelPlugin.Mod
./kernelcli KernelObjects.Run obj/amd64/KernelPlugin.Obj
# Hello from a loaded module!
```

Fox needs the kernel interfaces at compile time; at run time the hello plugin
needs just `KernelPlugin.Obj` and `kernelcli`. Its call goes directly to the
procedure linked into the runner.

### Passing operands to a loaded command

With a `--` separator, `KernelObjects.Run` calls the fingerprint-checked
`KernelPlugin.Command*(CONST args: KernelArguments.List): SIGNED32` instead
of `KernelPlugin.Run`. Put object paths before `--` and command operands
after it. The separator alone passes an empty list. As with `Run`, the
command's result is the process exit status.

```sh
../../aoe Compiler.Compile -p=KernelAMD64 ../../examples/commands/Echo.Mod
../../aoe Compiler.Compile -p=KernelAMD64 ../../examples/plugin/echo/KernelPlugin.Mod
./kernelcli KernelObjects.Run obj/amd64/KernelPlugin.Obj -- 'two words' '' last
```

The echo example prints one line per operand: `two words`, a blank line, then
`last`. The list borrows Linux argv strings, or the parser's word storage for
`kernelcli -c`. Use `args.count` and `KernelArguments.Item(args,index)` to
read each NUL-terminated word; the list and strings are read-only and valid
only during the call. No `.Sym` files are needed at run time.

### Running a command by name

From `kernel/amd64` after building `cli.Tool`:

```sh
../../aoe Compiler.Compile -p=KernelAMD64 ../../examples/commands/Echo.Mod
./kernelcli Echo.Run 'two words' '' last
```

After checking built-ins, `kernelcli Module.Procedure` looks in the current
project's **trusted** `obj/amd64/Module.Obj` and discovers imports beside it.
The object must offer `Module`. Both name components must be simple ASCII
identifiers of at most 127 bytes. Before initializing modules, the loader
checks the Fox fingerprint for a supported exported procedure signature:

- `PROCEDURE Run*(CONST args: KernelArguments.List): SIGNED32` receives every
  following word as an operand, including `--`, and returns an exit status.
- `PROCEDURE Run*` returns status 0 on normal return. It can read operands
  through `KernelArguments.CurrentItem(index: SIGNED64): ADDRESS`. The
  zero-based lookup returns the address of a NUL-terminated word, or zero
  when the index is out of range. An empty operand has a nonzero address.
  Commands written against polpo's argument API can instead import the
  loadable `POLPO.Texts` subset (`Reader`, `OpenArgs`, `Arg`), built by
   `cli.Tool` and imported as `Texts IN POLPO`.
   See [Polpo source compatibility](POLPO-COMPATIBILITY.md#command-arguments).
- In the wide shell, `PROCEDURE Run*(context: Commands.Context)` also works.
  Compile against the wide installation's `Commands.Sym`. The loader provides
  a seekable argument stream and the stage's stdin, stdout, and stderr, flushes
  output on return, and propagates command failure. `Commands.NoMatch` returns
  status 1 without a generic error message. The argument stream quotes spaces
  and empty words; operands which the A2 stream grammar cannot represent are
  rejected. The resident `Commands` and `Streams` supply the context and its
  stream methods, not the hosted activation API or arbitrary direct exports.

These forms work in `-c` command lines, scripts, and pipelines. `CurrentItem`
returns zero during module initialization and on worker threads. The loader
binds the decoded operands for the command call and restores the
previous view before unloading. Commands must not retain the context or
modify or retain the borrowed strings. For example, compile `../../examples/commands/PlainEcho.Mod`
after `Echo.Mod` and run `./kernelcli PlainEcho.Run 'two words' '' last`.

Internally, a checked module and its imports can be mapped without executing
code. The loader can bind all supported commands in the requested module
from the same object bytes it relocates; commands from its imports are not
exposed through that handle. The first call initializes dependencies and the
target in one worker scope. Later calls, even to a different command, retain
the image's globals. Each call still joins its workers before returning. Writable
roots stay registered until close, so the caller must keep the handle at
a stable address and must not copy it or use it concurrently.

The loader also has a session API for serial calls to trusted named commands.
It keeps an initialized import in one mapping and resolves later imports
against that mapping's checked symbols. Commands of a previously imported
module use that same instance. Each call joins workers even if their bodies
are in an earlier mapping. The session retains up to 64 images and releases
them in reverse order when closed; there is no individual unload.

In the wide preview, start `aoe --retain-modules` to use this loader for
single foreground module commands. Put the flag before `--config` if you
use both. Configuration files, sourced scripts, legacy recipes and nested
shells share the same retained module state. Redirections apply only to the
command. Built-ins and command listings keep their existing behavior.
Loadable commands in pipelines and background jobs still use fresh copies;
they do not share retained globals. Without the flag, all module commands
are one-shot.

`System.ListModules`, `System.IsLoaded Module` and `System.ListCommands Module`
inspect the retained registry without loading anything. `System.ListModules`
lists initialized modules in dependency-first order; `-l` (`--ln`) separates
names with line breaks, and `-r` (`--reverse`) reverses the order. The registry
includes retained imports and excludes built-ins, statically linked runtime
modules, and objects that are merely available on disk. Wide objects do not
provide the hosted module CRC, so `--crc` is not supported. Use a bare module
name to discover commands in an object that is not retained. These inspection
commands can run in a pipeline or background job, where they see the registry
as it existed when the stage was forked.

`System.Load Module` explicitly initializes and retains a module without
running a command. It accepts modules with no commands and does not rerun
initializers for a module already in the registry. Run it as a single
foreground command in a shell started with `--retain-modules`. It waits for
workers started during initialization; only explicitly load modules whose
initializers and workers can finish without a later command.

Use the flag only with trusted objects. Retained commands run in the shell's
process, so a fatal trap can terminate the shell. To pick up a recompiled
object that is already retained, start a new shell.

A bare module name lists the commands declared by that object:

```sh
./kernelcli Echo
# Echo.Run
```

Listing reads only `obj/amd64/Echo.Obj`. It checks the module name, ABI marker
and callable code aliases, and prints one qualified name per line after reading
the entire object. A module with no matching commands produces no output.
No `.Sym`, imports or module initialization are needed; a listed command may
still have a missing dependency when invoked.

Use `./kernelcli --modules` to find module names before inspecting one. It
scans the current project's `obj/amd64/` directory, printing names in ASCII
order (up to 256 matching modules). Only readable regular `Name.Obj` files
that offer `Name`, match the kernel ABI and contain a callable command are
listed. Symbolic links and special files are skipped. Like a single-module
listing, the scan neither resolves imports nor executes module code.

When the executable is installed as `bin/amd64/kernelcli`, named commands,
their imports and completion also look in the installation's `obj/amd64/`
directory. Linux `/proc/self/exe` locates that installation even through a
symlink or after moving it. Project objects take precedence: a present but
invalid local object is not replaced by an installed one. Without procfs,
local lookup still works. Explicit object paths continue to use sibling
imports and do not search the installation. `kernelcc` and `kernelld` work
from the same `bin/amd64/` layout; compilation still writes its artifacts to
the project by default.

For hosted compatibility, start from `Loader.LoadObj`, `GenericLinker` and
`Modules.Initialize` as the reference contracts. The hosted loader locates
`@Module`, relies on heap layouts and roots, resolves exports and initializes
imports. Freestanding `--metaData=simple` objects omit that full descriptor;
sharing the v8 container does not make their runtimes interchangeable.

Next steps:

1. Keep the existing `aoe` entry point until the freestanding shell passes
   the hosted CLI contracts, including the hosted command set and installed
   module lookup. Shell syntax and session features alone are not parity.
2. Bring up the services needed by more commands, including files, streams,
   heap/root management and full module metadata. Keep the compiler and linker
   loadable rather than requiring every tool in the initial image. Switch the
   default `aoe` name only after the new runner can run the CLI suite and rebuild
   itself; keep the working libc-backed bootstrap available as `aoec` then.
3. Keep both deployment modes: load a command's `.Obj` with `aoe`, or build
   the same application into a standalone, libc-free Linux ELF with
   `program.Make`. Polpo's `programming.md` describes the model: select a
   module body or an exported command, link its dependency closure, and
   optionally select a different target architecture. The bootstrap can
   produce such ELFs today with the build tools; `program.Make` is still to
   be implemented. Keep core libraries usable from the CLI without GUI
   imports; add UI services in a separate layer.

Target objects and runtime exports must match the target CPU. Test amd64
natively; use QEMU when bringing up a different architecture. Each target
needs a suitable compiler backend, syscall and startup code, thread ABI and
executable layout, with its own `obj/<arch>/` directory.

The eventual windowing system and running polpo inside the same process should
build on stable runtime and service interfaces. In-process calls and shared
memory do not by themselves provide isolation or make Linux syscalls function
calls; the interface between aoe services and the host kernel must stay clear.
