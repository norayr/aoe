MODULE KernelRawImages;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelIO;

(* A bounded, non-executable flat image. Symbol slots come from the same
   name/fingerprint table used to check all input objects. Deferred patches
   allow forward references without reopening any input file. *)
CONST Base* = 08048000H; Slots* = 2048; MaxBytes = 262144;
TYPE Patch = RECORD slot, section, at, width: SIGNED32; relative: BOOLEAN; addend: SIGNED64 END;
	Block = RECORD group, align, start, size, target: SIGNED32 END;
	Location = RECORD section, offset: SIGNED32 END;
	Image* = OBJECT
	VAR data: ARRAY MaxBytes OF CHAR; location: ARRAY Slots OF Location;
		blocks: ARRAY Slots OF Block; sections: SIGNED32;
		patches: ARRAY 4096 OF Patch; count, used: SIGNED32;

		PROCEDURE Section*(slot: SIGNED32; kind, fixed, align, size: SIGNED64): BOOLEAN;
		BEGIN
			IF (fixed # 0) OR (align > 4096) OR ((align > 0) & (Base MOD align # 0)) OR
				(sections = Slots) OR (size > MaxBytes-used) THEN RETURN FALSE END;
			IF kind <= 2 THEN blocks[sections].group := SIGNED32(kind) (* entry, init, exit *)
			ELSIF size = 0 THEN blocks[sections].group := 4
			ELSE blocks[sections].group := 3 END;
			blocks[sections].align := SIGNED32(align); blocks[sections].start := used; blocks[sections].size := SIGNED32(size);
			location[slot].section := sections; location[slot].offset := 0; INC(sections); INC(used,SIGNED32(size));
			RETURN TRUE
		END Section;

		PROCEDURE Alias*(slot: SIGNED32; offset: SIGNED64);
		BEGIN location[slot].section := sections-1; location[slot].offset := SIGNED32(offset) END Alias;

		PROCEDURE Byte*(offset: SIGNED64; ch: CHAR);
		BEGIN data[blocks[sections-1].start+offset] := ch END Byte;

		PROCEDURE Remember*(slot: SIGNED32; mode, at, width, addend: SIGNED64): BOOLEAN;
		BEGIN
			IF count = LEN(patches) THEN RETURN FALSE END;
			patches[count].slot := slot; patches[count].relative := mode = 1;
			patches[count].section := sections-1; patches[count].at := SIGNED32(at); patches[count].width := SIGNED32(width);
			patches[count].addend := addend; INC(count); RETURN TRUE
		END Remember;

		(* AMD64 emits little-endian, unscaled byte-aligned patch fields.
		   Compute S+A or S+A-P, checking representability before truncation. *)
		PROCEDURE Write*(): BOOLEAN;
		VAR i, j, width, group, pos, at, slot, section: SIGNED32; value, delta, a, limit: SIGNED64;
			padding: ARRAY 4096 OF CHAR;
		BEGIN
			pos := 0;
			FOR i := 0 TO LEN(padding)-1 DO padding[i] := 0X END;
			FOR group := 0 TO 4 DO FOR i := 0 TO sections-1 DO
				IF blocks[i].group = group THEN
					IF blocks[i].align > 1 THEN INC(pos,(-pos) MOD blocks[i].align) END;
					IF blocks[i].size > MaxBytes-pos THEN RETURN FALSE END;
					blocks[i].target := pos; INC(pos,blocks[i].size)
				END
			END END;
			FOR i := 0 TO count-1 DO
				slot := patches[i].slot; section := patches[i].section;
				delta := Base+blocks[location[slot].section].target+location[slot].offset; a := patches[i].addend;
				IF patches[i].relative THEN DEC(delta, Base+blocks[section].target+patches[i].at) END;
				IF ((delta > 0) & (a > MAX(SIGNED64)-delta)) OR ((delta < 0) & (a < MIN(SIGNED64)-delta)) THEN RETURN FALSE END;
				value := delta+a; width := patches[i].width;
				IF width < 64 THEN
					IF patches[i].relative THEN
						limit := LSH(SIGNED64(1),width-1); IF (value < -limit) OR (value >= limit) THEN RETURN FALSE END
					ELSIF (value < 0) OR (value >= LSH(SIGNED64(1),width)) THEN RETURN FALSE END
				END;
				at := blocks[section].start+patches[i].at;
				FOR j := 0 TO width DIV 8-1 DO
					data[at+j] := CHR(value MOD 256); value := LSH(value,-8)
				END
			END;
			pos := 0;
			FOR group := 0 TO 4 DO FOR i := 0 TO sections-1 DO
				IF blocks[i].group = group THEN
					IF KernelIO.WriteAll(1,padding,blocks[i].target-pos) # 0 THEN RETURN FALSE END;
					IF KernelIO.WriteRange(1,data,blocks[i].start,blocks[i].size) # 0 THEN RETURN FALSE END;
					pos := blocks[i].target+blocks[i].size
				END
			END END;
			RETURN TRUE
		END Write;
	END Image;

END KernelRawImages.
