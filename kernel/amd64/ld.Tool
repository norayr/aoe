# Run after build.Tool, streams.Tool and linker.Tool: ../../aoe < ld.Tool
# Keep the hosted LinuxAMD64ELF.Obj beside this distinct kernel incarnation.
Compiler.Compile -p=KernelAMD64 --define=UNIX,AMD64,KERNEL_ELF ../../source/LinuxAMD64ELF.Mod
Compiler.Compile -p=KernelAMD64 KernelArguments.Mod
Compiler.Compile -p=KernelAMD64 KernelLinker.Mod
Compiler.Compile -p=KernelAMD64 KernelLD.Mod
Linker.Link -p=Linux64 --fileFormat=ELF64 --path=obj/amd64/ --fileName=kernelld --executable KernelArguments KernelInstances Builtins KernelLD
