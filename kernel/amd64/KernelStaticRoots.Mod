MODULE KernelStaticRoots;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments;

CONST AtPhdr = 3; AtPhent = 4; AtPhnum = 5;
	Load = 1; Dynamic = 2; Interp = 3;
	ReadExec = 5; ReadWrite = 6;
	HeaderBytes = 64; ProgramHeaderBytes = 56;

(* Find the static Linker ELF64 image's sole writable segment. The first
   PT_LOAD covers the ELF header at its link address (not a PIE load bias).
   ELF64 p_memsz includes any zero-initialized globals, not just file bytes. *)
PROCEDURE Writable*(VAR first,limit: ADDRESS): BOOLEAN;
VAR headers,entry,va,start,stop: ADDRESS; count,i,offset,bytes: SIGNED64;
	kind,flags: SIGNED32;
BEGIN
	first := 0; limit := 0; start := 0; stop := 0;
	headers := Args.AuxValue(AtPhdr); count := Args.AuxValue(AtPhnum);
	IF (headers <= HeaderBytes) OR (count <= 0) OR (count > 65535) OR
		(Args.AuxValue(AtPhent) # ProgramHeaderBytes) THEN RETURN FALSE END;
	FOR i := 0 TO count-1 DO
		entry := headers+i*ProgramHeaderBytes;
		SYSTEM.GET(entry,kind); SYSTEM.GET(entry+4,flags);
		IF (kind = Dynamic) OR (kind = Interp) THEN RETURN FALSE END;
		IF i = 0 THEN
			SYSTEM.GET(entry+8,offset); SYSTEM.GET(entry+16,va);
			IF (kind # Load) OR (flags # ReadExec) OR (offset # 0) OR (va # headers-HeaderBytes) THEN RETURN FALSE END
		END;
		IF (kind = Load) & ODD(flags DIV 2) THEN
			SYSTEM.GET(entry+16,va); SYSTEM.GET(entry+40,bytes);
			IF (flags # ReadWrite) OR (start # 0) OR (va <= 0) OR (bytes <= 0) OR (bytes > MAX(SIGNED64)-va) THEN RETURN FALSE END;
			start := va; stop := va+bytes
		END
	END;
	first := start; limit := stop; RETURN TRUE
END Writable;

END KernelStaticRoots.
