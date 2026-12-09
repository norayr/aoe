# Run from this directory: ../../aoe < build.Tool
# This builds the runtime and kernelhello. To build kernelcopy next: ../../aoe < copy.Tool
# Bootstrap the hosted ELF64 linker from source with the installed compiler.
Compiler.Compile -p=Unix64 ../../source/LinuxAMD64ELF.Mod
Compiler.Compile -p=Unix64 ../../source/Linker.Mod
# Compile the target Builtins before any implicit Fox calls to it. Otherwise
# an installed bootstrap can use its own Builtins.Sym while a bare one cannot.
Compiler.Compile -p=KernelAMD64 ../../source/AMD64.Builtins.Mod
Compiler.Compile -p=KernelAMD64 ../../source/LinuxAMD64Syscalls.Mod
Compiler.Compile -p=KernelAMD64 KernelArguments.Mod
Compiler.Compile -p=KernelAMD64 KernelCommandNames.Mod
Compiler.Compile -p=KernelAMD64 KernelObjectPaths.Mod
Compiler.Compile -p=KernelAMD64 KernelSignals.Mod
Compiler.Compile -p=KernelAMD64 KernelStacks.Mod
Compiler.Compile -p=KernelAMD64 KernelFutexes.Mod
Compiler.Compile -p=KernelAMD64 KernelMutexes.Mod
Compiler.Compile -p=KernelAMD64 Heaps.Mod
Compiler.Compile -p=KernelAMD64 KernelThreads.Mod
Compiler.Compile -p=KernelAMD64 KernelNotifications.Mod
Compiler.Compile -p=KernelAMD64 KernelMonitors.Mod
Compiler.Compile -p=KernelAMD64 KernelInstances.Mod
Compiler.Compile -p=KernelAMD64 KernelPipes.Mod
Compiler.Compile -p=KernelAMD64 KernelMain.Mod
Compiler.Compile -p=KernelAMD64 KernelStart.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelhello --executable LinuxAMD64Syscalls KernelMain KernelStart
