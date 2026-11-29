MODULE KernelRuntimeExports;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, H := KernelObjectHeaders, KernelIO;

(* The linux-amd64-v1 resident interface. Keep the procedure type beside its
   Fox fingerprint so the static build also checks the implementation. *)
CONST WriteLineFP = 08967640985FA2F25H;
TYPE LineWriter = PROCEDURE(fd: SIGNED32; CONST message: ARRAY OF CHAR): SIGNED64;

PROCEDURE Resident*(CONST h: H.Header; module: SIGNED32): BOOLEAN;
BEGIN RETURN H.SegmentIs(h,module,"KernelIO") END Resident;

(* Called only for names whose first segment identifies a resident module. *)
PROCEDURE Lookup*(CONST h: H.Header; CONST name: H.Name; VAR fingerprint: SIGNED64): ADDRESS;
VAR write: LineWriter;
BEGIN
	IF H.SegmentIs(h,name[1],"WriteLine") & (name[2] = -1) THEN
		write := KernelIO.WriteLine; fingerprint := WriteLineFP; RETURN SYSTEM.VAL(ADDRESS,write)
	END;
	RETURN 0
END Lookup;

END KernelRuntimeExports.
