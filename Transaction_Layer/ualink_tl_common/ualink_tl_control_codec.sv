`ifndef UALINK_TL_CONTROL_CODEC_SV
`define UALINK_TL_CONTROL_CODEC_SV

// Flow Control / NOP field, one sector (spec table 5-38). CMD: {VC credit, VC, 3-bit
// count}. Data: {VC credit, VC, 5-bit count}. All zero = NOP.
typedef struct packed {
  logic [3:0] ftype;
  logic [5:0] req_cmd;
  logic [5:0] rsp_cmd;
  logic [7:0] req_data;
  logic [7:0] rsp_data;
} tl_fc_field_t;

// ----------------------------------------------------------------------------
// ualink_tl_control_codec : uncompressed request, uncompressed response and flow
//   control fields <-> bits (spec 5.9.1, 5.9.2, 5.9.6), TL messages (5.1.2).
//   decode_* return "" when the field is legal, else what is wrong with it.
// ----------------------------------------------------------------------------
class ualink_tl_control_codec;

  localparam logic [3:0] FTYPE_FC        = 4'h0;
  localparam logic [3:0] FTYPE_REQ       = 4'h1;
  localparam logic [3:0] FTYPE_RSP       = 4'h2;
  localparam logic [3:0] FTYPE_COMP_REQ  = 4'h3;
  localparam logic [3:0] FTYPE_COMP_RSP1 = 4'h4;
  localparam logic [3:0] FTYPE_COMP_RSP  = 4'h5;

  localparam logic [7:0] MSG_NOP       = 8'h00;
  localparam logic [7:0] MSG_INIT_DONE = 8'h01;   // Initial Credit Release Complete
  localparam logic [7:0] MSG_POISON    = 8'h20;

  static function bit cmd_supported(logic [5:0] cmd);
    return cmd inside {TL_RD, TL_WR, TL_WR_FULL, TL_UPLI_WR_MSG, TL_ATOMIC_R, TL_ATOMIC_NR};
  endfunction

  static function logic [127:0] encode_req(uncompressed_req_e r);
    r.ftype = FTYPE_REQ;
    r.cload = '0;          // no address cache
    r.cway  = '0;
    return r;
  endfunction

  static function string decode_req(logic [127:0] bits, output uncompressed_req_e r);
    r = bits;
    if (r.ftype !== FTYPE_REQ)  return $sformatf("request FTYPE is 0x%0h, not 0x1", r.ftype);
    if ($isunknown(bits))       return "request field has X or Z bits";
    if (!cmd_supported(r.cmd))  return $sformatf("request command 0x%02h is not supported", r.cmd);
    if ((r.cmd inside {TL_ATOMIC_R, TL_ATOMIC_NR}) && r.numbeats != 0)
      return $sformatf("Atomic with NUMBEATS %0d, only one beat is legal", r.numbeats);
    return "";
  endfunction

  static function logic [63:0] encode_rsp(uncompressed_rsp_e r);
    r.ftype = FTYPE_RSP;
    r.spare = '0;
    if (!r.rd_wr) begin    // Write Response: LEN, OFFSET and LAST are not valid, set to 0
      r.len    = '0;
      r.offset = '0;
      r.last   = '0;
    end
    return r;
  endfunction

  static function string decode_rsp(logic [63:0] bits, output uncompressed_rsp_e r);
    r = bits;
    if (r.ftype !== FTYPE_RSP) return $sformatf("response FTYPE is 0x%0h, not 0x2", r.ftype);
    if ($isunknown(bits))      return "response field has X or Z bits";
    if (!r.rd_wr && (r.len != 0 || r.offset != 0 || r.last != 0))
      return "Write Response with LEN, OFFSET or LAST not 0";
    return "";
  endfunction

  // message half-flit: type in the low-order byte, 31-byte payload above it
  static function logic [255:0] encode_msg(logic [7:0] msg_type, logic [247:0] payload = '0);
    return {payload, msg_type};
  endfunction

endclass: ualink_tl_control_codec

`endif // UALINK_TL_CONTROL_CODEC_SV
