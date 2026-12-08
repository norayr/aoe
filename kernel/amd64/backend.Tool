# Append after checker.Tool in the same hosted compiler session.
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/AMD64.Reals.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/CRC.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxSections.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxBinaryCode.Mod
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/FoxBackend.Mod
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/FoxFrontend.Mod
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/Compiler.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxOberonFrontend.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxIntermediateCode.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxIntermediateBackend.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxAMD64InstructionSet.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxAMD64Assembler.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxGenericObjectFile.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxCodeGenerators.Mod
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/FoxAMDBackend.Mod
Compiler.Compile -p=KernelAMD64Wide KernelCompileCommand.Mod
Compiler.Compile -p=KernelAMD64Wide KernelCC.Mod
Compiler.Compile -p=KernelAMD64Wide KernelLinkCommand.Mod
Compiler.Compile -p=KernelAMD64Wide KernelContextCall.Mod
Compiler.Compile -p=KernelAMD64Wide KernelLoadedWorkers.Mod
