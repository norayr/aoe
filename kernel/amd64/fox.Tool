# Run after build.Tool, streams.Tool, linker.Tool and files.Tool.
Compiler.Compile -p=KernelAMD64 KernelLog.Mod
Compiler.Compile -p=KernelAMD64 Commands.Mod
Compiler.Compile -p=KernelAMD64 Debugging.Mod
Compiler.Compile -p=KernelAMD64 ../../source/Options.Mod
Compiler.Compile -p=KernelAMD64 --define=UNIX,AMD64,KERNEL_FOX ../../source/FoxBasic.Mod
Compiler.Compile -p=KernelAMD64 ../../source/FoxScanner.Mod
