MODULE KernelBuiltinNames;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments;

CONST Copy* = "KernelCopy.Run"; WC* = "KernelWC.Run";
	Inspect* = "KernelObjects.Inspect"; Check* = "KernelObjects.Check";
	Relocate* = "KernelObjects.Relocate"; Run* = "KernelObjects.Run";
	ShellCopy* = "Shell.Copy"; ShellHelp* = "Shell.Help"; ShellVersion* = "Shell.Version"; ShellClear* = "Shell.Clear";
	ShowFile* = "System.ShowFile"; Show* = "System.Show"; Ln* = "System.Ln";
	Source* = "Shell.Source"; Start* = "Shell.Start"; RunFile* = "Shell.RunFile"; Wait* = "Shell.Wait";
	Alias* = "Shell.Alias"; Unalias* = "Shell.Unalias"; LoadAliases* = "Shell.LoadAliases"; SaveAliases* = "Shell.SaveAliases";
	#IF KERNEL_WIDE_SHELL THEN
	Compile* = "Compiler.Compile"; Link* = "Linker.Link";
	DoFile* = "System.DoFile"; DoCommands* = "System.DoCommands";
	Time* = "System.Time"; SystemWait* = "System.Wait";
	ListModules* = "System.ListModules"; IsLoaded* = "System.IsLoaded"; ListCommands* = "System.ListCommands";
	LoadModule* = "System.Load";
	#END

TYPE Offer* = PROCEDURE {DELEGATE}(CONST text: ARRAY OF CHAR): BOOLEAN;

PROCEDURE IsModule*(name: ADDRESS): BOOLEAN;
BEGIN
	#IF KERNEL_WIDE_SHELL THEN
	IF Args.Matches(name,"Compiler") OR Args.Matches(name,"Linker") THEN RETURN TRUE END;
	#END
	RETURN Args.Matches(name,"KernelCopy") OR Args.Matches(name,"KernelObjects") OR Args.Matches(name,"KernelWC") OR
		Args.Matches(name,"Shell") OR Args.Matches(name,"System")
END IsModule;

PROCEDURE Modules*(offer: Offer): BOOLEAN;
BEGIN
	#IF KERNEL_WIDE_SHELL THEN
	IF ~offer("Compiler") THEN RETURN FALSE END;
	#END
	IF ~offer("KernelCopy") OR ~offer("KernelObjects") OR ~offer("KernelWC") THEN RETURN FALSE END;
	#IF KERNEL_WIDE_SHELL THEN
	IF ~offer("Linker") THEN RETURN FALSE END;
	#END
	RETURN offer("Shell") & offer("System")
END Modules;

PROCEDURE Walk(module,sought: ADDRESS; offer: Offer): BOOLEAN;
	PROCEDURE Visit(CONST name: ARRAY OF CHAR): BOOLEAN;
	BEGIN IF sought # 0 THEN RETURN ~Args.Matches(sought,name) END; RETURN offer(name) END Visit;
BEGIN
	#IF KERNEL_WIDE_SHELL THEN
	IF Args.Matches(module,"Compiler") THEN RETURN Visit(Compile)
	ELSIF Args.Matches(module,"Linker") THEN RETURN Visit(Link) END;
	#END
	IF Args.Matches(module,"KernelCopy") THEN RETURN Visit(Copy)
	ELSIF Args.Matches(module,"KernelObjects") THEN RETURN Visit(Check) & Visit(Inspect) & Visit(Relocate) & Visit(Run)
	ELSIF Args.Matches(module,"KernelWC") THEN RETURN Visit(WC)
	ELSIF Args.Matches(module,"Shell") THEN
		RETURN Visit(Alias) & Visit(ShellClear) & Visit(ShellCopy) & Visit(ShellHelp) & Visit(LoadAliases) &
			Visit(RunFile) & Visit(SaveAliases) & Visit(Source) & Visit(Start) & Visit(Unalias) & Visit(ShellVersion) & Visit(Wait)
	ELSIF Args.Matches(module,"System") THEN
		#IF KERNEL_WIDE_SHELL THEN
		IF ~Visit(DoCommands) OR ~Visit(DoFile) THEN RETURN FALSE END;
		IF ~Visit(IsLoaded) OR ~Visit(ListCommands) OR ~Visit(ListModules) OR ~Visit(LoadModule) THEN RETURN FALSE END;
		#END
		IF ~Visit(Ln) OR ~Visit(Show) OR ~Visit(ShowFile) THEN RETURN FALSE END;
		#IF KERNEL_WIDE_SHELL THEN
		RETURN Visit(Time) & Visit(SystemWait)
		#ELSE
		RETURN TRUE
		#END
	END;
	RETURN TRUE
END Walk;

PROCEDURE Commands*(module: ADDRESS; offer: Offer): BOOLEAN;
BEGIN RETURN Walk(module,0,offer) END Commands;

PROCEDURE Contains*(module,name: ADDRESS): BOOLEAN;
BEGIN RETURN ~Walk(module,name,NIL) END Contains;

END KernelBuiltinNames.
