# Run after build.Tool in this directory: ../../aoe < wc.Tool
Compiler.Compile -p=KernelAMD64 KernelArguments.Mod
Compiler.Compile -p=KernelAMD64 KernelIO.Mod
Compiler.Compile -p=KernelAMD64 KernelWordCount.Mod
Compiler.Compile -p=KernelAMD64 KernelWC.Mod
Compiler.Compile -p=KernelAMD64 KernelWCStart.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelwc --executable KernelArguments KernelInstances KernelWCStart
