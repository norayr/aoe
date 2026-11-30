MODULE KernelCLI;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Line := KernelCommandLine, B := KernelBuiltinNames, Shell := KernelShellSession,
	KernelPrompt, KernelCopy, KernelWC, KernelObjects, KernelCommandList, KernelIO, Sys := LinuxAMD64Syscalls;

PROCEDURE Dispatch(name: ADDRESS; CONST operands: Args.List): SIGNED64;
BEGIN
	IF Args.Matches(name,"--help") & (operands.count = 0) THEN
		IF (KernelIO.WriteLine(1, "usage: kernelcli KernelCopy.Run [file|-]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelWC.Run < input") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Inspect [--sections] < module.Obj") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Check [--kernel-abi] module.Obj [dependency.Obj ...]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Relocate module.Obj [dependency.Obj ...] > image.bin") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Run KernelPlugin.Obj [dependency.Obj ...] [-- [operand ...]]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Module.Procedure [operand ...]   (loads obj/amd64/Module.Obj)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Module   (lists commands without running the module)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli --modules   (lists modules with typed commands)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli   (prompt with Tab completion, or command lines on stdin)") # 0) OR
			(KernelIO.WriteLine(1, "       prompt/batch: append & to run in background; wait joins all jobs") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Shell.Source script.Tool   (runs a script)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli -c 'command [operands]'") # 0) THEN RETURN 1 END;
		RETURN 0
	END;
	IF Args.Matches(name, "--modules") THEN
		IF operands.count # 0 THEN KernelIO.ErrorLine("kernelcli: --modules takes no operands"); RETURN 2 END;
		RETURN KernelCommandList.Modules()
	ELSIF Args.Matches(name,B.Copy) THEN RETURN KernelCopy.Run(operands)
	ELSIF Args.Matches(name,B.WC) THEN RETURN KernelWC.Run(operands)
	ELSIF Args.Matches(name,B.Inspect) THEN RETURN KernelObjects.Inspect(operands)
	ELSIF Args.Matches(name,B.Check) THEN RETURN KernelObjects.Check(operands)
	ELSIF Args.Matches(name,B.Relocate) THEN RETURN KernelObjects.Relocate(operands)
	ELSIF Args.Matches(name,B.Run) THEN RETURN KernelObjects.Run(operands)
	ELSE RETURN KernelObjects.Dispatch(name,operands) END
END Dispatch;

PROCEDURE Main(): SIGNED64;
VAR name: ADDRESS; operands: Args.List; session: Shell.Session; quit: BOOLEAN; result: SIGNED64;
BEGIN
	name := Args.At(1); IF name = 0 THEN RETURN KernelPrompt.Run(Dispatch) END;
	IF Args.Matches(name, "-c") THEN
		IF Args.count # 3 THEN KernelIO.ErrorLine("kernelcli: -c requires one command string"); RETURN 2 END;
		Shell.Init(session); result := Shell.Execute(session,Dispatch,Args.At(2),TRUE,quit); RETURN Shell.Finish(session,result)
	END;
	Args.Slice(2,operands);
	IF Line.IsSource(name) THEN
		Shell.Init(session); result := Shell.SourceCommand(session,Dispatch,operands); RETURN Shell.Finish(session,result)
	END;
	RETURN Dispatch(name,operands)
END Main;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;
END KernelCLI.
