# Run after build.Tool in this directory: ../../aoe < cli.Tool
Compiler.Compile -p=Unix64 --metaData=simple KernelArguments.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelIO.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelObjectHeaders.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelObjectSections.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelSymbolCheck.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelObjects.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelCommandLine.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelStreamCopy.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelCopy.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelWordCount.Mod
Compiler.Compile -p=Unix64 --metaData=simple --kernelMonitors KernelWC.Mod
Compiler.Compile -p=Unix64 --metaData=simple KernelCLI.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelcli --executable KernelArguments KernelInstances KernelCLI
