# Run after build.Tool in this directory: ../../aoe < cli.Tool
Compiler.Compile -p=KernelAMD64 KernelArguments.Mod
Compiler.Compile -p=KernelAMD64 POLPO.Texts.Mod
Compiler.Compile -p=KernelAMD64 KernelBuiltinNames.Mod
Compiler.Compile -p=KernelAMD64 KernelCommandNames.Mod
Compiler.Compile -p=KernelAMD64 KernelObjectPaths.Mod
Compiler.Compile -p=KernelAMD64 KernelIO.Mod
Compiler.Compile -p=KernelAMD64 KernelObjectHeaders.Mod
# Compile the A2 implementation for the freestanding ABI, not the hosted object.
Compiler.Compile -p=KernelAMD64 ../../source/AMD64.Builtins.Mod
Compiler.Compile -p=KernelAMD64 KernelImageRoots.Mod
Compiler.Compile -p=KernelAMD64 KernelStaticRoots.Mod
Compiler.Compile -p=KernelAMD64 KernelCollector.Mod
Compiler.Compile -p=KernelAMD64 KernelRuntimeExports.Mod
Compiler.Compile -p=KernelAMD64 KernelImports.Mod
Compiler.Compile -p=KernelAMD64 KernelRawImages.Mod
Compiler.Compile -p=KernelAMD64 KernelObjectSections.Mod
Compiler.Compile -p=KernelAMD64 LinuxAMD64Directories.Mod
Compiler.Compile -p=KernelAMD64 KernelCommandList.Mod
Compiler.Compile -p=KernelAMD64 KernelSymbolCheck.Mod
Compiler.Compile -p=KernelAMD64 KernelObjects.Mod
Compiler.Compile -p=KernelAMD64 KernelRedirection.Mod
Compiler.Compile -p=KernelAMD64 KernelCommandLine.Mod
Compiler.Compile -p=KernelAMD64 KernelPipeline.Mod
Compiler.Compile -p=KernelAMD64 KernelJobs.Mod
Compiler.Compile -p=KernelAMD64 KernelShellFiles.Mod
Compiler.Compile -p=KernelAMD64 KernelAliases.Mod
Compiler.Compile -p=KernelAMD64 KernelShellSession.Mod
Compiler.Compile -p=KernelAMD64 KernelPathCompletion.Mod
Compiler.Compile -p=KernelAMD64 KernelCommandEditor.Mod
Compiler.Compile -p=KernelAMD64 KernelPrompt.Mod
Compiler.Compile -p=KernelAMD64 KernelStreamCopy.Mod
Compiler.Compile -p=KernelAMD64 KernelShellIO.Mod
Compiler.Compile -p=KernelAMD64 KernelCopy.Mod
Compiler.Compile -p=KernelAMD64 KernelWordCount.Mod
Compiler.Compile -p=KernelAMD64 KernelWC.Mod
Compiler.Compile -p=KernelAMD64 KernelCLI.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelcli --executable KernelArguments KernelInstances KernelCLI
