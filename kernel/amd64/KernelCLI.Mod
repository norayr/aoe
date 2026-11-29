MODULE KernelCLI;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, KernelCopy, KernelWC, KernelIO, Sys := LinuxAMD64Syscalls;

PROCEDURE Main(): SIGNED64;
VAR name: ADDRESS; operands: Args.List;
BEGIN
	name := Args.At(1);
	IF (name = 0) OR ((Args.count = 2) & Args.Matches(name, "--help")) THEN
		IF (KernelIO.WriteLine(1, "usage: kernelcli KernelCopy.Run [file|-]") # 0) OR
			(KernelIO.WriteLine(1, "       kernelcli KernelWC.Run < input") # 0) THEN RETURN 1 END;
		RETURN 0
	END;
	Args.Slice(2, operands);
	IF Args.Matches(name, "KernelCopy.Run") THEN RETURN KernelCopy.Run(operands)
	ELSIF Args.Matches(name, "KernelWC.Run") THEN RETURN KernelWC.Run(operands)
	ELSE KernelIO.ErrorLine("kernelcli: unknown command (see --help)"); RETURN 2 END
END Main;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;
END KernelCLI.
