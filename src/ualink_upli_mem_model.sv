`ifndef UALINK_UPLI_MEM_MODEL_SV
`define UALINK_UPLI_MEM_MODEL_SV

// ============================================================================
// [mem-model] ualink_upli_mem_model : byte-addressed memory behind a completer
//
//   One per accelerator: ualink_system_config gives the application completers of
//   all its stations the same one (cfg.mem) and lists it by accelerator ID,
//   m_sys_cfg.mem[10'h00B]. Only bytes that were written are stored
//   (associative array), so any 64-bit address can be used.
//
//   Write : beat b, byte i goes to address  (ReqAddr & ~63) + 64*b + i
//           when OrigDataByteEn[i] = 1. Bytes with ByteEn = 0 are untouched.
//   Read  : RdRsp beat b, byte i comes from the same address.
//           A byte never written returns the fill value (fill_byte, or a
//           random byte when fill_random = 1) and is counted as unwritten.
//
//   Scoreboards and tests can peek/poke it directly:
//     m_cfg_b.comp_cfg[0].mem.read_byte(addr, written)
//     m_cfg_b.comp_cfg[0].mem.write_byte(addr, data)
// ============================================================================
class ualink_upli_mem_model extends uvm_object;

  `uvm_object_utils(ualink_upli_mem_model)

  localparam int BEAT_BYTES = `UPLI_MAX_ORIG_DATA_WIDTH / 8;   // 64

  // the memory: one entry per byte ever written
  bit [7:0] mem[bit [63:0]];

  // value returned for a byte that was never written
  bit [7:0] fill_byte   = 8'hA5;
  bit       fill_random = 0;

  // statistics
  int unsigned n_writes, n_reads, n_bytes_written, n_bytes_unwritten_read;

  // read notes for the transaction log, by note_key() (taken by the logger)
  protected string rd_note[int];

  function new(string name = "ualink_upli_mem_model");
    super.new(name);
  endfunction

  // 64-byte aligned base address of a request
  function bit [63:0] beat_base(bit [63:0] addr, int beat);
    return {addr[63:6], 6'b0} + 64'(BEAT_BYTES) * beat;
  endfunction

  // ---- byte access ----------------------------------------------------------
  function void write_byte(bit [63:0] addr, bit [7:0] data);
    mem[addr] = data;
  endfunction

  function bit [7:0] read_byte(bit [63:0] addr, output bit written);
    written = mem.exists(addr);
    if (written) return mem[addr];
    return fill_random ? 8'($urandom) : fill_byte;
  endfunction

  function bit is_written(bit [63:0] addr);
    return mem.exists(addr);
  endfunction

  // ---- beat access ----------------------------------------------------------
  // write one beat: returns the number of bytes stored
  function int write_beat(bit [63:0] base, bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0] data,
                          bit [BEAT_BYTES-1:0] be);
    int n = 0;
    for (int i = 0; i < BEAT_BYTES; i++)
      if (be[i]) begin
        mem[base + i] = data[8*i +: 8];
        n++;
      end
    n_bytes_written += n;
    return n;
  endfunction

  // read one beat. Bytes in [lo, hi) that were never written are added to
  // n_unwritten, and the first such address is kept in first_unwritten.
  function bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0] read_beat(bit [63:0] base, bit [63:0] lo,
                                                          bit [63:0] hi,
                                                          inout int n_unwritten,
                                                          inout bit [63:0] first_unwritten);
    bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0] d;
    bit w;
    for (int i = 0; i < BEAT_BYTES; i++) begin
      d[8*i +: 8] = read_byte(base + i, w);
      if (!w && (base + i) >= lo && (base + i) < hi) begin
        if (n_unwritten == 0) first_unwritten = base + i;
        n_unwritten++;
      end
    end
    return d;
  endfunction

  // ---- whole requests -------------------------------------------------------
  // store all OrigData beats of a write; returns bytes stored
  function int write_req(bit [63:0] addr,
                         bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0] data[$],
                         bit [BEAT_BYTES-1:0] be[$]);
    int n = 0;
    foreach (data[b])
      n += write_beat(beat_base(addr, b), data[b], (b < be.size()) ? be[b] : '1);
    n_writes++;
    return n;
  endfunction

  // fill nbeats read beats for a read of nbytes at addr; returns the number
  // of requested bytes that were never written
  function int read_req(bit [63:0] addr, int nbytes, int nbeats,
                        output bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0] data[],
                        output bit [63:0] first_unwritten);
    int n_unw = 0;
    first_unwritten = '0;
    data = new[nbeats];
    foreach (data[b])
      data[b] = read_beat(beat_base(addr, b), addr, addr + nbytes, n_unw, first_unwritten);
    n_reads++;
    n_bytes_unwritten_read += n_unw;
    return n_unw;
  endfunction

  // ---- notes for the transaction log ----------------------------------------
  // Tags are unique per port (spec 2.7.4.2)
  static function int note_key(int station, int port, int tag);
    return (station << 16) | (port << 14) | tag;
  endfunction

  function void put_rd_note(int key, string s);
    rd_note[key] = s;
  endfunction

  function string take_rd_note(int key);
    string s = "";
    if (rd_note.exists(key)) begin
      s = rd_note[key];
      rd_note.delete(key);
    end
    return s;
  endfunction

  function void clear();
    mem.delete();
    rd_note.delete();
  endfunction

  function int unsigned num_bytes();
    return mem.num();
  endfunction

  function string convert2string();
    return $sformatf("mem %s: %0d byte(s) stored, %0d write(s), %0d read(s), %0d unwritten byte(s) read (fill %s)",
                     get_name(), mem.num(), n_writes, n_reads, n_bytes_unwritten_read,
                     fill_random ? "random" : $sformatf("0x%02h", fill_byte));
  endfunction

endclass: ualink_upli_mem_model

`endif // UALINK_UPLI_MEM_MODEL_SV
