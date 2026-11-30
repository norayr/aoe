MODULE KernelStreamCopy;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelIO;

PROCEDURE Copy*(input, output: SIGNED32): SIGNED64;
VAR buffer: ARRAY 4096 OF CHAR; count, res: SIGNED64;
BEGIN
	LOOP
		count := KernelIO.Read(input, buffer);
		IF count <= 0 THEN RETURN count END; (* EOF or negative errno *)
		res := KernelIO.WriteAll(output, buffer, count); IF res # 0 THEN RETURN res END
	END
END Copy;

(* Borrows blocking descriptors; the caller keeps them open until join. *)
TYPE Worker* = OBJECT
	VAR input, output: SIGNED32; result-: SIGNED64;
	PROCEDURE &Init*(source, destination: SIGNED32);
	BEGIN input := source; output := destination END Init;
	BEGIN {ACTIVE} result := Copy(input, output)
	END Worker;

END KernelStreamCopy.
