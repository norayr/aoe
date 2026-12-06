# Run after build.Tool in this directory: ../../aoe < streams.Tool
# Build A2's original stream implementation for the freestanding ABI.
Compiler.Compile -p=KernelAMD64 ../../source/AMD64.Builtins.Mod
Compiler.Compile -p=KernelAMD64 ../../source/RealConversions.Mod
Compiler.Compile -p=KernelAMD64 ../../source/Streams.Mod
Compiler.Compile -p=KernelAMD64 LinuxAMD64Files.Mod
Compiler.Compile -p=KernelAMD64 KernelFileStreams.Mod
Compiler.Compile -p=KernelAMD64 KernelFileOutput.Mod
