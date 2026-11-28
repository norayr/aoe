# Run after build.Tool in this directory, using the rebuilt hosted compiler.
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelStreamCopy.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelCopy.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelcopy --executable KernelInstances KernelCopy
