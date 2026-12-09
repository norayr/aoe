MODULE MappedPeer;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT MappedSeed;

VAR bumps: SIGNED32;

PROCEDURE Bump*;
BEGIN MappedSeed.Bump; INC(bumps) END Bump;

END MappedPeer.
