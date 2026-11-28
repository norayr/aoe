# Run from this directory: ../../aoe < build.Tool
# This builds the runtime and kernelhello. To build kernelcopy next: ../../aoe < copy.Tool
# Bootstrap the hosted ELF64 linker from source with the installed compiler.
Compiler.Compile -p=Unix64 ../../source/Linker.Mod
Compiler.Compile -p=Unix64 --metaData=simple ../../source/LinuxAMD64Syscalls.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelStacks.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelThreads.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelFutexes.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelMutexes.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelNotifications.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelMonitors.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelInstances.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelPipes.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelMain.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelStart.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelhello --executable LinuxAMD64Syscalls KernelMain KernelStart
