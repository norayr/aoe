MODULE KernelRuntimeExports;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, H := KernelObjectHeaders, Args := KernelArguments, KernelIO;

(* The linux-amd64-v1 resident interface. Keep the procedure type beside its
   Fox fingerprint so the static build also checks the implementation. *)
CONST WriteLineFP = 08967640985FA2F25H; WriteAllFP = 0D6B040322D163295H; ItemFP = 06885E0B24F425AD0H;
	CurrentItemFP = 0CB67E277D7F2701BH;
TYPE LineWriter = PROCEDURE(fd: SIGNED32; CONST message: ARRAY OF CHAR): SIGNED64;
	Writer = PROCEDURE(fd: SIGNED32; CONST buffer: ARRAY OF CHAR; count: SIGNED64): SIGNED64;
	ItemReader = PROCEDURE(CONST args: Args.List; index: SIGNED64): ADDRESS;
	CurrentReader = PROCEDURE(index: SIGNED64): ADDRESS;

PROCEDURE Resident*(CONST h: H.Header; module: SIGNED32): BOOLEAN;
BEGIN RETURN H.SegmentIs(h,module,"KernelIO") OR H.SegmentIs(h,module,"KernelArguments") END Resident;

(* Called only for names whose first segment identifies a resident module. *)
PROCEDURE Lookup*(CONST h: H.Header; CONST name: H.Name; VAR fingerprint: SIGNED64): ADDRESS;
VAR line: LineWriter; write: Writer; item: ItemReader; current: CurrentReader;
BEGIN
	IF (name[1] < 0) OR (name[2] # -1) THEN RETURN 0 END;
	IF H.SegmentIs(h,name[0],"KernelIO") THEN
		IF H.SegmentIs(h,name[1],"WriteLine") THEN
			line := KernelIO.WriteLine; fingerprint := WriteLineFP; RETURN SYSTEM.VAL(ADDRESS,line)
		ELSIF H.SegmentIs(h,name[1],"WriteAll") THEN
			write := KernelIO.WriteAll; fingerprint := WriteAllFP; RETURN SYSTEM.VAL(ADDRESS,write)
		END
	ELSIF H.SegmentIs(h,name[0],"KernelArguments") THEN
		IF H.SegmentIs(h,name[1],"Item") THEN
			item := Args.Item; fingerprint := ItemFP; RETURN SYSTEM.VAL(ADDRESS,item)
		ELSIF H.SegmentIs(h,name[1],"CurrentItem") THEN
			current := Args.CurrentItem; fingerprint := CurrentItemFP; RETURN SYSTEM.VAL(ADDRESS,current)
		END
	END;
	RETURN 0
END Lookup;

END KernelRuntimeExports.
