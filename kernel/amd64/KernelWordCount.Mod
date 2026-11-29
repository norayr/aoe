MODULE KernelWordCount;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT P := KernelPipes, KernelIO;

TYPE Input* = OBJECT
	VAR pipe: P.Pipe; fd: SIGNED32; status-: SIGNED64;
	PROCEDURE &Init*(fd: SIGNED32; pipe: P.Pipe);
	BEGIN SELF.fd := fd; SELF.pipe := pipe END Init;
	PROCEDURE Pump(): SIGNED64;
	VAR buf: ARRAY 4096 OF CHAR; count, pos, n: SIGNED64;
	BEGIN
		LOOP
			count := KernelIO.Read(fd, buf); IF count <= 0 THEN RETURN count END;
			pos := 0;
			WHILE pos < count DO
				n := pipe.Write(buf, pos, count-pos); IF n < 0 THEN RETURN n END;
				INC(pos, n)
			END
		END
	END Pump;
	BEGIN {ACTIVE} status := Pump(); pipe.CloseWrite END Input;

	Counter* = OBJECT
	VAR pipe: P.Pipe; lines-, words-, bytes-, status-: SIGNED64;
	PROCEDURE &Init*(pipe: P.Pipe);
	BEGIN SELF.pipe := pipe END Init;
	PROCEDURE Count(): SIGNED64;
	VAR buf: ARRAY 4096 OF CHAR; n, i: SIGNED64; ch: CHAR; inWord: BOOLEAN;
	BEGIN
		inWord := FALSE;
		LOOP
			n := pipe.Read(buf, 0, LEN(buf)); IF n <= 0 THEN RETURN n END;
			IF n > MAX(SIGNED64)-bytes THEN RETURN -75 END;
			INC(bytes, n);
			FOR i := 0 TO n-1 DO
				ch := buf[i]; IF ch = 0AX THEN INC(lines) END;
				IF (ch = ' ') OR ((ch >= 09X) & (ch <= 0DX)) THEN inWord := FALSE
				ELSIF ~inWord THEN INC(words); inWord := TRUE END
			END
		END
	END Count;
	BEGIN {ACTIVE} status := Count(); pipe.CloseRead END Counter;

END KernelWordCount.
