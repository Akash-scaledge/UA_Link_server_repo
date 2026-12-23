`ifndef UALINK_TL_PACKET_SV
`define UALINK_TL_PACKET_SV

typedef enum bit { TL_PKT_REQ, TL_PKT_RSP } tl_packet_kind_e;

// ----------------------------------------------------------------------------
// ualink_tl_packet : one TL request or response with its data, before packing
//   into FLITs or after unpacking. This is the contract between the UPLI
//   adapters, the codecs, the TX/RX transactors and flow control.
// ----------------------------------------------------------------------------
class ualink_tl_packet extends uvm_object;

  `uvm_object_utils(ualink_tl_packet)

  tl_packet_kind_e   kind;
  uncompressed_req_e req;          // valid for TL_PKT_REQ
  uncompressed_rsp_e rsp;          // valid for TL_PKT_RSP
  bit [511:0]        data[$];      // 64-byte beats, beat 0 first
  bit [63:0]         be[$];        // requests with data: byte enables per beat
  bit [3:0]          poison;       // bit b = beat b is corrupt (spec 5.3)

  function new(string name = "ualink_tl_packet");
    super.new(name);
    req = '0;
    rsp = '0;
  endfunction

  function bit is_rsp();
    return kind == TL_PKT_RSP;
  endfunction

  // 64-byte beats this packet carries; one data credit each
  function int unsigned data_beats();
    if (is_rsp()) return rsp.rd_wr ? rsp.len + 1 : 0;      // rd_wr: 1 = Read Response
    return req.cmd[5] ? req.numbeats + 1 : 0;              // cmd[5]: OrigData follows
  endfunction

  // A half-flit of byte enables follows the data of every request with data,
  // except WriteFull (spec 5.1.1; UPLI Write Message: section 9, table 9-16).
  function bit has_be_half();
    return !is_rsp() && req.cmd[5] && req.cmd != TL_WR_FULL;
  endfunction

  // 32-byte data half-flits implied by the control field
  function int unsigned num_data_halves();
    return 2 * data_beats() + has_be_half();
  endfunction

  function bit [1:0] vchan();
    return is_rsp() ? rsp.vchan : req.vchan;
  endfunction

  function bit pool();
    return is_rsp() ? rsp.pool : req.pool;
  endfunction

  function void set_pool(bit p);
    if (is_rsp()) rsp.pool = p;
    else          req.pool = p;
  endfunction

  function bit [10:0] tag();
    return is_rsp() ? rsp.tag : req.tag;
  endfunction

  virtual function void do_copy(uvm_object rhs);
    ualink_tl_packet r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) `uvm_fatal("TL_PACKET", "do_copy: wrong type")
    kind = r.kind;  req = r.req;  rsp = r.rsp;
    data = r.data;  be  = r.be;   poison = r.poison;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    ualink_tl_packet r;
    if (!$cast(r, rhs)) return 0;
    if (kind != r.kind || poison != r.poison || data.size() != r.data.size() || be.size() != r.be.size()) return 0;
    if (is_rsp() ? (rsp !== r.rsp) : (req !== r.req)) return 0;
    foreach (data[i]) if (data[i] != r.data[i]) return 0;
    foreach (be[i])   if (be[i]   != r.be[i])   return 0;
    return 1;
  endfunction

  virtual function string convert2string();
    string what = "WrRsp";
    string psn  = "";
    if (rsp.rd_wr)   what = "RdRsp";
    if (poison != 0) psn = $sformatf(", poisoned beats %04b", poison);
    if (is_rsp())
      return $sformatf("%s Tag=0x%0h Status=%0d VC=%0d Pool=%0b Src=0x%0h Dst=0x%0h, %0d beat(s)%s",
                       what, rsp.tag, rsp.status, rsp.vchan, rsp.pool,
                       rsp.srcaccid, rsp.dstaccid, data_beats(), psn);
    return $sformatf("Req Cmd=0x%02h Tag=0x%0h Addr=0x%0h Len=%0d VC=%0d Pool=%0b Src=0x%0h Dst=0x%0h, %0d beat(s)%s",
                     req.cmd, req.tag, {req.addr, 2'b00}, req.len, req.vchan, req.pool,
                     req.srcaccid, req.dstaccid, data_beats(), psn);
  endfunction

endclass: ualink_tl_packet

`endif // UALINK_TL_PACKET_SV
