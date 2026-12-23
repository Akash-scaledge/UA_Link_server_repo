`ifndef UALINK_TL_DATA_CODEC_SV
`define UALINK_TL_DATA_CODEC_SV

typedef logic [255:0] tl_half_flit_t;

// ----------------------------------------------------------------------------
// ualink_tl_data_codec : 64-byte beats and byte enables <-> 32-byte half-flits
//   Beat b -> half 2b (bytes 0..31), half 2b+1 (bytes 32..63), in order.
//   Requests with byte enables get one more half at the end.
//
//   BYTE ENABLE PLACEMENT ("the Atomic rule", spec 5.1.1)
//   A request stays inside one 256-byte block of memory. The byte enable half has
//   256 bits, so bit n always means byte n OF THAT BLOCK, not byte n of the
//   transfer. A 64-byte transfer at offset 128 uses bits 128..191. Per beat that is
//   64-bit slot  ReqAddr[7:6] + b.  The spec states this for Atomics only; for
//   Writes it leaves the placement open, and this VIP uses the same rule for both.
//
//   Data is sent as it is, also bytes that are not enabled. A poisoned beat has both
//   its halves replaced by Poisoned Data messages (spec 5.3).
// ----------------------------------------------------------------------------
class ualink_tl_data_codec;

  // 64-bit slot of the byte enable half used by beat b
  static function int unsigned be_slot(ualink_tl_packet p, int unsigned b);
    return (p.req.addr[5:4] + b) % 4;       // req.addr = ReqAddr[56:2]
  endfunction

  // halves[i] with is_msg[i] = 1 travels with its message indicator set
  static function void split(ualink_tl_packet p, output tl_half_flit_t halves[], output bit is_msg[]);
    tl_half_flit_t h;
    int unsigned nb = p.data_beats();
    halves = new[p.num_data_halves()];
    is_msg = new[p.num_data_halves()];
    for (int unsigned b = 0; b < nb; b++)
      for (int unsigned k = 0; k < 2; k++) begin
        h = (b < p.data.size()) ? p.data[b][256*k +: 256] : '0;
        if (p.poison[b]) h[7:0] = ualink_tl_control_codec::MSG_POISON;
        halves[2*b + k] = h;
        is_msg[2*b + k] = p.poison[b];
      end
    if (p.has_be_half()) begin
      h = '0;
      for (int unsigned b = 0; b < nb; b++)
        h[64*be_slot(p, b) +: 64] = (b < p.be.size()) ? p.be[b] : '1;
      halves[2*nb] = h;
    end
  endfunction

  // fills data, be and poison of p, whose control field is already decoded.
  // Returns "" or what is wrong.
  static function string join_halves(ualink_tl_packet p, tl_half_flit_t halves[$], bit is_msg[$]);
    int unsigned nb = p.data_beats();
    p.data.delete();
    p.be.delete();
    p.poison = '0;
    if (halves.size() != p.num_data_halves() || is_msg.size() != halves.size())
      return $sformatf("%0d data half-flits, expected %0d", halves.size(), p.num_data_halves());
    for (int unsigned b = 0; b < nb; b++) begin
      if (is_msg[2*b] != is_msg[2*b+1])
        return $sformatf("only one half of beat %0d is poisoned", b);
      p.poison[b] = is_msg[2*b];
      p.data.push_back({halves[2*b+1], halves[2*b]});
    end
    if (p.has_be_half()) begin
      if (is_msg[2*nb]) return "a byte enable half-flit is poisoned";
      for (int unsigned b = 0; b < nb; b++) p.be.push_back(halves[2*nb][64*be_slot(p, b) +: 64]);
    end
    else if (!p.is_rsp())
      repeat (nb) p.be.push_back('1);       // WriteFull
    return "";
  endfunction

endclass: ualink_tl_data_codec

`endif // UALINK_TL_DATA_CODEC_SV
