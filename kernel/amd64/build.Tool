# Run from this directory: ../../aoe < build.Tool
Compiler.Compile -p=Unix64 --metaData=simple ../../source/LinuxAMD64Syscalls.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelMain.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelStart.Mod
Linker.Link -p=Linux64 --path=obj/amd64/ --fileName=kernelhello --executable LinuxAMD64Syscalls KernelMain KernelStart
