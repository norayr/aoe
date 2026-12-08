# Append after parser.Tool.
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxFingerprinter.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxPrintout.Mod
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/FoxFormats.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxSemanticChecker.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxInterfaceComparison.Mod
Compiler.Compile -p=KernelAMD64Wide --define=UNIX,AMD64,KERNEL_FOX ../../source/FoxTextualSymbolFile.Mod
