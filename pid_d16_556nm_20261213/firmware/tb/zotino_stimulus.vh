    `include "boot_profile.vh"
    localparam integer Z0=`CH1_ZERO, Z10=`CH1_FULL;
    function automatic integer raw_at_uw(input integer u);
        raw_at_uw = Z0 + $rtoi((Z10-Z0)*(u/40000.0) + 0.5);
    endfunction
