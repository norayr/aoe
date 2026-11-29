# Run after build.Tool in this directory: ../../aoe < copy.Tool
Compiler.Compile -p=Unix64 --metaData=simple KernelArguments.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelIO.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelStreamCopy.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelCopy.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelCopyStart.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelcopy --executable KernelArguments KernelInstances KernelCopyStart
