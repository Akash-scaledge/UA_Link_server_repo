`ifndef UALINK_DL_FLIT_SV
`define UALINK_DL_FLIT_SV

// ----------------------------------------------------------------------------
// One 640-byte DL Flit (spec 6.3). Only the bytes are stored; every field is
// read from and written to them, so no decoded copy can go stale.
// ----------------------------------------------------------------------------
class ualink_dl_flit extends uvm_sequence_item;

  ualink_dl_raw_t raw;   // raw[i] = byte i, byte 0 is sent first

  int unsigned    id;    // running number for debug, not compared

  `uvm_object_utils(ualink_dl_flit)

  function new(string name = "ualink_dl_flit");
    super.new(name);
  endfunction

  // --------------------------------------------------------------------------
  // Payload sectors
  // --------------------------------------------------------------------------
  // Byte offset of byte b of payload sector s (Figure 6-4). A segment header or
  // the flit header takes the place of some bytes, which move to a later row, so
  // seven sectors are split. All others are four consecutive bytes.
  static function int sector_offset(int s, int b);
    case (s)
      31:  return (b < 3)  ? 64  + b : 131;
      47:  return (b < 3)  ? 128 + b : 194;
      63:  return (b < 2)  ? 192 + b : 256 + b;
      79:  return (b < 2)  ? 256 + b : 319 + b;
      95:  return (b == 0) ? 320     : 384 + b;
      111: return (b == 0) ? 384     : 447 + b;
      156: return (b < 3)  ? 576 + b : 627;
      default: ;
    endcase
    if (s < 16)  return 4*s + b;
    if (s < 143) return 4*(s + 1) + b;
    if (s < 154) return 4*(s + 2) + b;
    return 4*(s + 3) + b;
  endfunction

  function bit [31:0] get_sector(int s);
    for (int b = 0; b < 4; b++) get_sector[8*b +: 8] = raw[sector_offset(s, b)];
  endfunction

  function void set_sector(int s, bit [31:0] value);
    for (int b = 0; b < 4; b++) raw[sector_offset(s, b)] = value[8*b +: 8];
  endfunction

  // --------------------------------------------------------------------------
  // Headers
  // --------------------------------------------------------------------------
  static function int seg_hdr_offset(int seg);
    return 67 + 128*seg;
  endfunction

  function ualink_dl_seg_hdr_t get_seg_hdr(int seg);
    return ualink_dl_seg_hdr_t'(raw[seg_hdr_offset(seg)]);
  endfunction

  function void set_seg_hdr(int seg, ualink_dl_seg_hdr_t hdr);
    raw[seg_hdr_offset(seg)] = hdr;
  endfunction

  // The specification does not state the byte order of the flit header.
  // Working assumption A1: FH0 = bits [7:0], FH2 = bits [23:16].
  function ualink_dl_flit_hdr_t get_hdr();
    return ualink_dl_flit_hdr_t'({raw[UALINK_DL_HDR_OFFSET + 2],
                                  raw[UALINK_DL_HDR_OFFSET + 1],
                                  raw[UALINK_DL_HDR_OFFSET]});
  endfunction

  function void set_hdr(ualink_dl_flit_hdr_t hdr);
    {raw[UALINK_DL_HDR_OFFSET + 2],
     raw[UALINK_DL_HDR_OFFSET + 1],
     raw[UALINK_DL_HDR_OFFSET]} = hdr;
  endfunction

  // The same three bytes, read as the header of a Command Flit
  function ualink_dl_cmd_hdr_t get_cmd_hdr();
    return ualink_dl_cmd_hdr_t'(get_hdr());
  endfunction

  function void set_cmd_hdr(ualink_dl_cmd_hdr_t hdr);
    set_hdr(ualink_dl_flit_hdr_t'(hdr));
  endfunction

  function bit is_payload();
    ualink_dl_flit_hdr_t hdr = get_hdr();
    return hdr.payload;
  endfunction

  // Ack or Replay Request, with payload or without (spec 6.6.3.2)
  function bit is_command();
    ualink_dl_flit_hdr_t hdr = get_hdr();
    return hdr.op == UALINK_DL_OP_ACK || hdr.op == UALINK_DL_OP_REQUEST;
  endfunction

  // --------------------------------------------------------------------------
  // CRC (spec 6.3.7): 802.3 CRC-32 over all 640 bytes with the CRC field as 0.
  // Bit i of the result is the coefficient of x^i; CRC0 holds x0..x7. This is
  // the reverse of the bit order of an Ethernet FCS.
  // --------------------------------------------------------------------------
  // One table step does the work of eight single-bit steps.
  protected static bit [31:0] s_crc_table[256];
  protected static bit        s_crc_table_ready;

  protected static function void build_crc_table();
    bit [31:0] r;
    for (int i = 0; i < 256; i++) begin
      r = i;
      repeat (8) r = r[0] ? ((r >> 1) ^ 32'hEDB8_8320) : (r >> 1);
      s_crc_table[i] = r;
    end
    s_crc_table_ready = 1;
  endfunction

  function bit [31:0] calc_crc();
    bit [31:0] r = '1;
    if (!s_crc_table_ready) build_crc_table();
    for (int i = 0; i < UALINK_DL_FLIT_BYTES; i++) begin
      if (i < UALINK_DL_CRC_OFFSET) r[7:0] = r[7:0] ^ raw[i];
      r = (r >> 8) ^ s_crc_table[r[7:0]];
    end
    r = ~r;                                        // here bit 0 = x31, as in Ethernet
    for (int i = 0; i < 32; i++) calc_crc[i] = r[31 - i];
  endfunction

  function bit [31:0] get_crc();
    for (int b = 0; b < 4; b++) get_crc[8*b +: 8] = raw[UALINK_DL_CRC_OFFSET + b];
  endfunction

  function void set_crc(bit [31:0] crc);
    for (int b = 0; b < 4; b++) raw[UALINK_DL_CRC_OFFSET + b] = crc[8*b +: 8];
  endfunction

  // --------------------------------------------------------------------------
  // UVM object methods
  // --------------------------------------------------------------------------
  virtual function void do_copy(uvm_object rhs);
    ualink_dl_flit r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) begin
      `uvm_fatal("DL_FLIT", "do_copy: wrong type")
      return;
    end
    raw = r.raw;
    id  = r.id;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    ualink_dl_flit r;
    if (!$cast(r, rhs)) return 0;
    return super.do_compare(rhs, comparer) && raw == r.raw;
  endfunction

  virtual function void do_print(uvm_printer printer);
    super.do_print(printer);
    printer.print_string("dl_flit", convert2string());
  endfunction

  virtual function string convert2string();
    ualink_dl_flit_hdr_t hdr = get_hdr();
    ualink_dl_cmd_hdr_t  cmd = get_cmd_hdr();
    string               seq = $sformatf("seq=%0d", hdr.seq_no);
    if (is_command()) seq = $sformatf("ackReqSeq=%0d seqLo=%0d", cmd.ack_req_seq, cmd.seq_lo);
    return $sformatf("DL Flit id=%0d op=%03b payload=%0b %s SH=%02h %02h %02h %02h %02h CRC=%02h %02h %02h %02h",
                     id, hdr.op, hdr.payload, seq,
                     raw[seg_hdr_offset(0)], raw[seg_hdr_offset(1)], raw[seg_hdr_offset(2)],
                     raw[seg_hdr_offset(3)], raw[seg_hdr_offset(4)],
                     raw[UALINK_DL_CRC_OFFSET],     raw[UALINK_DL_CRC_OFFSET + 1],
                     raw[UALINK_DL_CRC_OFFSET + 2], raw[UALINK_DL_CRC_OFFSET + 3]);
  endfunction

  // All 640 bytes, 16 per line, in the format of the expected-flit file
  virtual function string hex_dump();
    hex_dump = "";
    for (int row = 0; row < UALINK_DL_FLIT_BYTES/16; row++) begin
      hex_dump = {hex_dump, $sformatf("%03d:", 16*row)};
      for (int b = 0; b < 16; b++) hex_dump = {hex_dump, $sformatf(" %02h", raw[16*row + b])};
      hex_dump = {hex_dump, "\n"};
    end
  endfunction

endclass: ualink_dl_flit

`endif // UALINK_DL_FLIT_SV
