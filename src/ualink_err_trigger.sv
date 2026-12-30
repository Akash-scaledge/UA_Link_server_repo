`ifndef UALINK_ERR_TRIGGER_SV
`define UALINK_ERR_TRIGGER_SV

// ----------------------------------------------------------------------------
// ualink_err_trigger : decides which candidates an error injector hits. Used by the
//   injectors of all three layers. A candidate is one thing that the injector could
//   change, for example one OrigData beat; the injector calls fire() for each one.
//     arm(n, count)   hit candidate n (1 = the next one) and the count - 1 after it
//     arm_rate(r)     hit r of 1000 candidates at random, until disarm()
// ----------------------------------------------------------------------------
class ualink_err_trigger extends uvm_object;

  `uvm_object_utils(ualink_err_trigger)

  protected int unsigned m_first;      // 0 = not armed
  protected int unsigned m_last;
  protected int unsigned m_rate;

  int unsigned n_seen;                 // candidates since the last arm
  int unsigned n_hit;                  // hits since the last arm

  function new(string name = "ualink_err_trigger");
    super.new(name);
  endfunction

  virtual function void arm(int unsigned n = 1, int unsigned count = 1);
    disarm();
    n_seen  = 0;
    n_hit   = 0;
    m_first = (n == 0) ? 1 : n;
    m_last  = m_first + count - 1;
  endfunction

  virtual function void arm_rate(int unsigned per_1000);
    disarm();
    n_seen = 0;
    n_hit  = 0;
    m_rate = per_1000;
  endfunction

  // n_seen and n_hit keep their values
  virtual function void disarm();
    m_first = 0;
    m_last  = 0;
    m_rate  = 0;
  endfunction

  virtual function bit is_armed();
    return m_rate != 0 || (m_first != 0 && n_seen < m_last);
  endfunction

  virtual function bit fire();
    if (!is_armed()) return 0;
    n_seen++;
    if (m_rate != 0) fire = ($urandom_range(999, 0) < m_rate);
    else             fire = (n_seen >= m_first && n_seen <= m_last);
    if (fire) n_hit++;
  endfunction

endclass: ualink_err_trigger

`endif // UALINK_ERR_TRIGGER_SV
