MODULE KernelSymbolCheck;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT H := KernelObjectHeaders, S := KernelObjectSections, Args := KernelArguments,
	KernelIO, Sys := LinuxAMD64Syscalls;

CONST Separator = 1FX; Slots = 2048;
TYPE Entry = RECORD key: SIGNED32; defined: BOOLEAN; offered, needed: SIGNED64 END;
	Table = OBJECT
	VAR entries: ARRAY Slots OF Entry; strings: ARRAY 65536 OF CHAR; used: SIGNED32;
		strict, tagged: BOOLEAN;
		(* Segment separators cannot collide with bytes in a segment: JoinName
		   rejects control characters. Keep a literal '.' in a segment intact. *)
		PROCEDURE Find(CONST key: ARRAY OF CHAR): SIGNED32;
		VAR n, i, slot, probes: SIGNED32;
		BEGIN
			n := 0; slot := 0;
			WHILE key[n] # 0X DO slot := (slot*31+ORD(key[n])) MOD Slots; INC(n) END;
			FOR probes := 1 TO Slots DO
				IF entries[slot].key = 0 THEN
					IF n+1 > LEN(strings)-used THEN RETURN -1 END;
					entries[slot].key := used+1;
					FOR i := 0 TO n DO strings[used+i] := key[i] END;
					INC(used,n+1); RETURN slot
				END;
				i := 0;
				WHILE key[i] = strings[entries[slot].key-1+i] DO
					IF key[i] = 0X THEN RETURN slot END; INC(i)
				END;
				slot := (slot+1) MOD Slots
			END;
			RETURN -1
		END Find;

		PROCEDURE Error(slot: SIGNED32; CONST message: ARRAY OF CHAR): BOOLEAN;
		VAR i, pos: SIGNED32; text: ARRAY 1024 OF CHAR; ignored: SIGNED64;
		BEGIN
			pos := entries[slot].key-1; i := 0;
			WHILE strings[pos+i] # 0X DO
				IF strings[pos+i] = Separator THEN text[i] := '.' ELSE text[i] := strings[pos+i] END; INC(i)
			END;
			text[i] := 0X; ignored := KernelIO.WriteAll(2,message,LEN(message)-1); KernelIO.ErrorLine(text);
			RETURN FALSE
		END Error;

		PROCEDURE Symbol(kind: SIGNED32; CONST h: H.Header; CONST name: H.Name; fp: SIGNED64): BOOLEAN;
		VAR key: ARRAY 1024 OF CHAR; slot: SIGNED32;
		BEGIN
			IF strict & (kind = S.Section) & (name[1] >= 0) & H.SegmentIs(h,name[1],"@KernelABI") THEN
				IF tagged OR (h.offers.count # 1) OR (name[0] # h.offers.entry[0][0]) OR
					(h.offers.entry[0][1] # -1) OR ~H.SegmentIs(h,name[2],"linux-amd64-v1") OR (name[3] # -1) THEN
					KernelIO.ErrorLine("incompatible kernel ABI marker"); RETURN FALSE
				END;
				tagged := TRUE
			END;
			IF ~H.JoinName(h,name,Separator,key) THEN RETURN FALSE END;
			slot := Find(key);
			IF slot < 0 THEN KernelIO.ErrorLine("symbol table limit exceeded"); RETURN FALSE END;
			IF kind = S.Reference THEN
				IF fp # 0 THEN
					IF (entries[slot].needed # 0) & (entries[slot].needed # fp) THEN RETURN Error(slot,"conflicting references: ") END;
					entries[slot].needed := fp
				END
			ELSE
				IF entries[slot].defined THEN RETURN Error(slot,"duplicate definition: ") END;
				entries[slot].defined := TRUE; entries[slot].offered := fp
			END;
			RETURN TRUE
		END Symbol;

		PROCEDURE Complete(): BOOLEAN;
		VAR i: SIGNED32;
		BEGIN
			FOR i := 0 TO Slots-1 DO
				IF entries[i].key # 0 THEN
					IF ~entries[i].defined THEN RETURN Error(i,"unresolved: ") END;
					IF (entries[i].needed # 0) & (entries[i].needed # entries[i].offered) THEN RETURN Error(i,"fingerprint mismatch: ") END
				END
			END;
			RETURN TRUE
		END Complete;
	END Table;

PROCEDURE Check*(CONST args: Args.List): SIGNED64;
VAR table: Table; r: H.Reader; h: H.Header; first, i, fd, closed: SIGNED64; ok, strict: BOOLEAN;
BEGIN
	strict := Args.Matches(Args.Item(args,0),"--kernel-abi");
	IF strict THEN first := 1 ELSE first := 0 END;
	IF args.count = first THEN KernelIO.ErrorLine("usage: kernelcli KernelObjects.Check [--kernel-abi] module.Obj [dependency.Obj ...]"); RETURN 2 END;
	NEW(table); IF table = NIL THEN KernelIO.ErrorLine("cannot allocate symbol table"); RETURN 1 END;
	table.strict := strict;
	FOR i := first TO args.count-1 DO
		REPEAT fd := Sys.Call6(257,-100,Args.Item(args,i),0,0,0,0) UNTIL fd # -4;
		IF fd < 0 THEN KernelIO.ErrorLine("cannot open object file"); RETURN 1 END;
		table.tagged := FALSE;
		H.Open(r,SIGNED32(fd)); ok := H.Read(r,h) & S.Read(r,h,table.Symbol);
		closed := Sys.Call3(3,fd,0,0);
		IF ~ok OR (closed # 0) THEN KernelIO.ErrorLine("object check failed"); RETURN 1 END;
		IF strict & ~table.tagged THEN KernelIO.ErrorLine("missing kernel ABI marker"); RETURN 1 END
	END;
	IF ~table.Complete() THEN RETURN 1 END;
	RETURN 0
END Check;

END KernelSymbolCheck.
