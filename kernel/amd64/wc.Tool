# Run after build.Tool in this directory: ../../aoe < wc.Tool
Compiler.Compile -p=Unix64 --metaData=simple KernelArguments.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelIO.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelWordCount.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelWC.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelWCStart.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelwc --executable KernelArguments KernelInstances KernelWCStart
