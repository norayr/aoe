# Run after build.Tool and streams.Tool: ../../aoe < linker.Tool
# Compile the A2 object format and generic linker. KernelLog supplies stderr.
Compiler.Compile -p=KernelAMD64 KernelIO.Mod
Compiler.Compile -p=KernelAMD64 KernelLog.Mod
Compiler.Compile -p=KernelAMD64 ../../source/BitSets.Mod
Compiler.Compile -p=KernelAMD64 ../../source/Strings.Mod
Compiler.Compile -p=KernelAMD64 ../../source/StringPool.Mod
Compiler.Compile -p=KernelAMD64 ../../source/ObjectFile.Mod
Compiler.Compile -p=KernelAMD64 ../../source/Diagnostics.Mod
Compiler.Compile -p=KernelAMD64 ../../source/GenericLinker.Mod
