MODULE KernelCLI;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, B := KernelBuiltinNames, Cmd := KernelCommandLine, Shell := KernelShellSession, KernelObjectPaths,
	KernelPrompt, KernelCopy, KernelWC, KernelObjects, KernelCommandList, KernelShellIO, KernelIO,
	Sys := LinuxAMD64Syscalls, Loader := KernelSymbolCheck
	#IF KERNEL_WIDE_SHELL THEN
	, KernelCompileCommand, KernelLinkCommand, KernelSystemClock, KernelSystemModules
	#END
	;

PROCEDURE Dispatch(CONST stage: Cmd.Stage; CONST modules: Loader.Session): SIGNED64;
VAR name: ADDRESS; operands: Args.List;
BEGIN
	name := stage.name; operands := stage.args;
	IF ((Args.Matches(name,"--help") OR Args.Matches(name,"-h")) & (operands.count = 0)) OR
		Args.Matches(name,"help") OR Args.Matches(name,B.ShellHelp) THEN
		IF (KernelIO.WriteLine(1, "usage: kernelcli KernelCopy.Run [file|-]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelWC.Run < input") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Shell.Copy < input") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli System.ShowFile file") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Inspect [--sections] < module.Obj") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Check [--kernel-abi] module.Obj [dependency.Obj ...]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Relocate module.Obj [dependency.Obj ...] > image.bin") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelObjects.Run KernelPlugin.Obj [dependency.Obj ...] [-- [operand ...]]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Module.Procedure [operand ...]   (loads obj/amd64/Module.Obj)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Module   (lists commands without running the module)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli --modules   (lists modules with callable commands)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli   (prompt with Tab completion, or command lines on stdin)") # 0) OR
			(KernelIO.WriteLine(1, "       prompt/batch: append & to run in background; wait joins all jobs") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Shell.Source script.Tool   (runs a script)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli --config=file.Tool [command [operands]]") # 0) OR
		(KernelIO.WriteLine(1, "       kernelcli -c 'command [operands]'") # 0) THEN RETURN 1 END;
		#IF KERNEL_WIDE_SHELL THEN
		IF (KernelIO.WriteLine(1, "       kernelcli Compiler.Compile [Fox options] source.Mod ...") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli Linker.Link --fileFormat=ELF64 --executable --fileName=OUTPUT MODULE ...") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli System.DoFile recipe.Tool   (runs tilde-delimited commands)") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli --retain-modules [--config=file.Tool] [command [operands]]") # 0) THEN RETURN 1 END;
		#END
		RETURN 0
	END;
	#IF KERNEL_WIDE_SHELL THEN
	IF Args.Matches(name,B.Compile) THEN RETURN KernelCompileCommand.Run(operands)
	ELSIF Args.Matches(name,B.Link) THEN RETURN KernelLinkCommand.Run(operands)
	ELSIF Args.Matches(name,B.Time) THEN RETURN KernelSystemClock.Time()
	ELSIF Args.Matches(name,B.ListModules) THEN RETURN KernelSystemModules.ListModules(modules,operands)
	ELSIF Args.Matches(name,B.IsLoaded) THEN RETURN KernelSystemModules.IsLoaded(modules,operands)
	ELSIF Args.Matches(name,B.ListCommands) THEN RETURN KernelSystemModules.ListCommands(modules,operands)
	ELSIF Args.Matches(name,B.SystemWait) THEN RETURN KernelSystemClock.Wait(operands) END;
	#END
	IF Args.Matches(name, "--modules") THEN
		IF operands.count # 0 THEN KernelIO.ErrorLine("kernelcli: --modules takes no operands"); RETURN 2 END;
		RETURN KernelCommandList.Modules()
	ELSIF Args.Matches(name,B.Copy) THEN RETURN KernelCopy.Run(operands)
	ELSIF Args.Matches(name,B.WC) THEN RETURN KernelWC.Run(operands)
	ELSIF Args.Matches(name,B.Inspect) THEN RETURN KernelObjects.Inspect(operands)
	ELSIF Args.Matches(name,B.Check) THEN RETURN KernelObjects.Check(operands)
	ELSIF Args.Matches(name,B.Relocate) THEN RETURN KernelObjects.Relocate(operands)
	ELSIF Args.Matches(name,B.Run) THEN RETURN KernelObjects.Run(operands)
	ELSIF Args.Matches(name,B.ShellCopy) THEN RETURN KernelShellIO.Copy()
	ELSIF Args.Matches(name,B.ShowFile) THEN RETURN KernelShellIO.ShowFile(operands)
	ELSIF Args.Matches(name,B.Show) THEN RETURN KernelShellIO.Show(stage)
	ELSIF Args.Matches(name,B.Ln) THEN RETURN KernelShellIO.Ln()
	ELSIF Args.Matches(name,"clear") OR Args.Matches(name,B.ShellClear) THEN RETURN KernelShellIO.Clear()
	ELSIF Args.Matches(name,"version") OR Args.Matches(name,B.ShellVersion) THEN RETURN KernelShellIO.Version()
	ELSE RETURN KernelObjects.Dispatch(name,operands) END
END Dispatch;

PROCEDURE Main(): SIGNED64;
VAR name,path: ADDRESS; operands: Args.List; session: Shell.Session; quit: BOOLEAN; result,index,config: SIGNED64;
	file: ARRAY 4096 OF CHAR; n: SIGNED32; ch,quote: CHAR;
BEGIN
	KernelObjectPaths.Init; result := Shell.Init(session,KernelPrompt.Run); IF result # 0 THEN RETURN result END;
	index := 1; name := Args.At(index);
	#IF KERNEL_WIDE_SHELL THEN
	IF Args.Matches(name,"--retain-modules") THEN Shell.EnableRetention(session); INC(index); name := Args.At(index) END;
	#END
	config := index;
	IF Args.MatchesPrefix(name,"--config=") THEN path := name+9; INC(index)
	ELSIF Args.Matches(name,"--config") THEN path := Args.At(index+1); INC(index,2)
	ELSE path := 0 END;
	IF index # config THEN
		IF (path = 0) OR Args.Matches(path,"") THEN KernelIO.ErrorLine("kernelcli: expected a configuration filename"); RETURN 2 END;
		SYSTEM.GET(path,ch); quote := ch;
		IF (quote = 22X) OR (quote = 27X) THEN
			n := 0; INC(path); SYSTEM.GET(path,ch);
			WHILE (ch # 0X) & (ch # quote) & (n < LEN(file)-1) DO file[n] := ch; INC(n); INC(path); SYSTEM.GET(path,ch) END;
			IF ch = quote THEN SYSTEM.GET(path+1,ch) ELSE ch := ' ' END;
			IF (ch # 0X) OR (n = 0) THEN KernelIO.ErrorLine("kernelcli: invalid quoted configuration filename"); RETURN 2 END;
			file[n] := 0X; path := ADDRESS OF file[0]
		END;
		result := Shell.Source(session,Dispatch,path); IF result # 0 THEN RETURN Shell.Finish(session,result) END;
		name := Args.At(index)
	END;
	IF name = 0 THEN RETURN Shell.Finish(session,KernelPrompt.Run(session,Dispatch)) END;
	IF Args.Matches(name, "-c") THEN
		IF Args.count # index+2 THEN KernelIO.ErrorLine("kernelcli: -c requires one command string"); RETURN Shell.Finish(session,2) END;
		result := Shell.Execute(session,Dispatch,Args.At(index+1),TRUE,quit)
	ELSE
		Args.Slice(index+1,operands); result := Shell.Invoke(session,Dispatch,name,operands)
	END;
	RETURN Shell.Finish(session,result)
END Main;

#IF KERNEL_WIDE_SHELL THEN
(* KernelArguments captures the initial stack in the opening. The compiler
   and its factories must finish their module bodies before dispatch. *)
BEGIN Sys.ExitThread(Main())
#ELSE
PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;
#END
END KernelCLI.
