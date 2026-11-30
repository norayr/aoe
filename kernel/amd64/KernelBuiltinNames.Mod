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

TYPE Offer* = PROCEDURE {DELEGATE}(CONST text: ARRAY OF CHAR): BOOLEAN;

PROCEDURE IsModule*(name: ADDRESS): BOOLEAN;
BEGIN
	RETURN Args.Matches(name,"KernelCopy") OR Args.Matches(name,"KernelObjects") OR Args.Matches(name,"KernelWC") OR
		Args.Matches(name,"Shell") OR Args.Matches(name,"System")
END IsModule;

PROCEDURE Modules*(offer: Offer): BOOLEAN;
BEGIN RETURN offer("KernelCopy") & offer("KernelObjects") & offer("KernelWC") & offer("Shell") & offer("System") END Modules;

PROCEDURE Walk(module,sought: ADDRESS; offer: Offer): BOOLEAN;
	PROCEDURE Visit(CONST name: ARRAY OF CHAR): BOOLEAN;
	BEGIN IF sought # 0 THEN RETURN ~Args.Matches(sought,name) END; RETURN offer(name) END Visit;
BEGIN
	IF Args.Matches(module,"KernelCopy") THEN RETURN Visit(Copy)
	ELSIF Args.Matches(module,"KernelObjects") THEN RETURN Visit(Check) & Visit(Inspect) & Visit(Relocate) & Visit(Run)
	ELSIF Args.Matches(module,"KernelWC") THEN RETURN Visit(WC)
	ELSIF Args.Matches(module,"Shell") THEN
		RETURN Visit(Alias) & Visit(ShellClear) & Visit(ShellCopy) & Visit(ShellHelp) & Visit(LoadAliases) &
			Visit(RunFile) & Visit(SaveAliases) & Visit(Source) & Visit(Start) & Visit(Unalias) & Visit(ShellVersion) & Visit(Wait)
	ELSIF Args.Matches(module,"System") THEN RETURN Visit(Ln) & Visit(Show) & Visit(ShowFile)
	END;
	RETURN TRUE
END Walk;

PROCEDURE Commands*(module: ADDRESS; offer: Offer): BOOLEAN;
BEGIN RETURN Walk(module,0,offer) END Commands;

PROCEDURE Contains*(module,name: ADDRESS): BOOLEAN;
BEGIN RETURN ~Walk(module,name,NIL) END Contains;

END KernelBuiltinNames.
