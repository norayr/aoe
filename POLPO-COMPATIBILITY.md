# Polpo source compatibility

The goal is to compile useful polpo Oberon-2 sources with aoe's Active Oberon
compiler and run them in aoe's runtime. This is source compatibility, not
binary compatibility: the compiler emits A2-format `.Obj` and `.Sym` files in
aoe's object directory. Existing polpo object files have their own format and
cannot simply be renamed or loaded as A2 modules.

`tests/polpo/regex.Mod` is an unchanged polpo source module. The test compiles
it into A2 modules, imports it from an aoe command, and exercises matching and
nonmatching strings. It runs in its own directory because aoe already ships a
different module named `regex`. This establishes one working example, not
general Oberon-2 compatibility. In particular, the test does not replace
aoe's adapted regex module, which contains fixes absent from the original.

## Command arguments

Hosted aoe uses `Commands.Context` and `Streams` and does not yet ship A2's
native Unicode `Texts` module. Keep that name available for an Active Oberon
port: its `Texts.Text` is a Unicode object, while polpo's `Texts.Text` is a
pointer to an Oberon text record. The Oberon compatibility code comes from
or targets polpo-system, not the ETH Oberon subsystem bundled with A2.
Further text and desktop work is deferred while aoe's lower-level A2 runtime
and threading move off libc.

For the argument API documented in polpo's `programming.md`, the
freestanding build compiles the aoe adapter `kernel/amd64/POLPO.Texts.Mod`,
not polpo's full module. Use
`IMPORT Texts IN POLPO;` when adapting a polpo client: the calls to
`Texts.Reader`, `Texts.OpenArgs`, and `Texts.Arg` are unchanged. Fox emits
`obj/amd64/POLPO-Texts.Obj` and `POLPO-Texts.Sym`; only the `.Obj` is needed
beside a compiled command at runtime. The module depends on the kernel
argument interface, not fonts, graphics, or text storage.

`OpenArgs` starts a reader at the first operand. `Arg` copies the next
already-decoded word, including an empty one, into a caller-owned buffer.
It returns `FALSE` at end of input or if the word will not fit; when it does
not fit, it consumes that word and leaves a terminated prefix if the buffer
has room. Because arguments come from argv rather than an Oberon text,
a literal `~` in an operand is not a terminator. This is only the command
argument subset, not a port of polpo's text editor or desktop APIs.

## Work needed

* Define the intended language dialect and integer, real, character, set,
  pointer and array semantics. The compatibility target is polpo's one-byte
  `CHAR`, 16-bit `INTEGER`, 32-bit `LONGINT` and 64-bit `HUGEINT`. On polpo x86,
  `SHORTINT`, `REAL` and `LONGREAL` are 8, 32 and 64 bits. The aoe
  compiler adds `SHORTINT`, `LONGINT`, `HUGEINT` and `LONGREAL` as aliases to
  `SIGNED8`, `SIGNED32`, `SIGNED64` and `FLOAT64`, respectively. It retains
  aoe amd64's 32-bit `INTEGER`, 64-bit `LONGINTEGER` and 64-bit `REAL`.
  These aliases do not provide complete polpo numeric semantics: in particular,
  the two languages' `INTEGER` and `REAL` still differ. Existing binaries need
  rebuilding before they can compile sources using the new names.
* Add targeted compile-and-execute tests for record extension, type-bound
  procedures, type guards, parameter passing, strings, arrays and modules.
  Make compiler changes behind an explicit compatibility mode where semantics
  would otherwise change existing Active Oberon programs.
* Provide compatible interfaces and implementations for the polpo services
  used by applications. `Kernel`, `Modules`, files, texts, displays and input
  are not made compatible merely by parsing the language. Conflicting module
  names and initialization order need an explicit integration design.
* Treat architecture-specific `SYSTEM` code and Linux0 assembly as ports, not
  portable Oberon-2. Polpo's x86 Linux0 uses 32-bit Linux syscall numbers and
  calling conventions, unlike aoe's current amd64 target.
* Test garbage collection, module unloading, command dispatch and shared-memory
  interactions across both styles of code before embedding a full polpo system
  in the aoe process. A second independent runtime or collector sharing memory
  cannot be assumed safe.

New aoe code uses explicit-width types such as `SIGNED32` and `UNSIGNED32`.
As A2 code is incorporated or changed, migrate its numeric types to explicit
widths, preserving architecture-specific host ABIs. Unchanged polpo fixtures
are intentionally exempt. The goal is to make the legacy names match polpo,
including 16-bit `INTEGER`, once the A2 code and module interfaces are ready.
Grow the fixture suite from real polpo modules and address demonstrated gaps;
changes to polpo's own tree are not required.

After the shell handoff, use polpo's console editor `none` as an end-to-end
source compatibility target. Fox already supports type-bound procedures;
the editor also needs compatible file and text operations, terminal modes,
command arguments and output, and symbol browsing (`browser.ShowDef`) for
source completion. In particular, polpo's `Texts` pulls in `Display` and
`Fonts` even for console programs, as described in polpo's `programming.md`.
Keep the text and file services usable without a UI backend rather than
making the desktop a prerequisite for the editor. This is a separate target
from continued development of the Active Oberon runtime.
