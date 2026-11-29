MODULE KernelWC;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, P := KernelPipes, WC := KernelWordCount,
	KernelIO, KernelInstances, Sys := LinuxAMD64Syscalls;

PROCEDURE Report(counter: WC.Counter): SIGNED64;
VAR buf: ARRAY 64 OF CHAR; pos: SIGNED32;
	PROCEDURE Number(n: SIGNED64);
	BEGIN
		IF n >= 10 THEN Number(n DIV 10) END;
		buf[pos] := CHR(ORD('0') + n MOD 10); INC(pos)
	END Number;
BEGIN
	pos := 0; Number(counter.lines); buf[pos] := ' '; INC(pos);
	Number(counter.words); buf[pos] := ' '; INC(pos);
	Number(counter.bytes); buf[pos] := 0AX;
	RETURN KernelIO.WriteAll(1, buf, pos+1)
END Report;

PROCEDURE Run(): SIGNED64;
VAR pipe: P.Pipe; input: WC.Input; counter: WC.Counter; res: SIGNED64;
BEGIN
	IF Args.count > 1 THEN KernelIO.ErrorLine("usage: kernelwc < input"); RETURN 2 END;
	NEW(pipe); IF pipe = NIL THEN RETURN 1 END;
	NEW(counter, pipe); IF counter = NIL THEN RETURN 1 END;
	NEW(input, 0, pipe);
	IF input = NIL THEN pipe.CloseWrite; res := KernelInstances.Join(counter); RETURN 1 END;
	res := KernelInstances.Join(input);
	IF (KernelInstances.Join(counter) # 0) OR (res # 0) THEN RETURN 1 END;
	IF (input.status # 0) OR (counter.status # 0) THEN KernelIO.ErrorLine("kernelwc: input failed"); RETURN 1 END;
	IF Report(counter) # 0 THEN RETURN 1 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Run()) END Start;

END KernelWC.
