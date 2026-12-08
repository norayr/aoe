# Append after the wide-ABI version of fox.Tool in the same compiler session.
Compiler.Compile -p=KernelAMD64Wide Clock.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/Dates.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxSyntaxTree.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxGlobal.Mod
Compiler.Compile -p=KernelAMD64Wide ../../source/FoxParser.Mod
