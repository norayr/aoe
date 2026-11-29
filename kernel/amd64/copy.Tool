# Run after build.Tool in this directory: ../../aoe < copy.Tool
Compiler.Compile -p=KernelAMD64 KernelArguments.Mod
Compiler.Compile -p=KernelAMD64 KernelIO.Mod
Compiler.Compile -p=KernelAMD64 KernelStreamCopy.Mod
Compiler.Compile -p=KernelAMD64 KernelCopy.Mod
Compiler.Compile -p=KernelAMD64 KernelCopyStart.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelcopy --executable KernelArguments KernelInstances KernelCopyStart
