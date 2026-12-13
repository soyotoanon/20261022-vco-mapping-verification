"""Compare every converter port, including its bit index, with the R29C readback."""
import json
from pathlib import Path
import re


ROOT = Path(__file__).resolve().parents[1]
XDC_PIN = re.compile(r"set_property\s+-dict\s+\{([^}]+)\}\s+"
                     r"\[get_ports\s+(?:\{([^}]+)\}|(\w+))\]")


def read_xdc(path):
    pins, balls = {}, set()
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        command = line.partition("#")[0].strip()
        if "PACKAGE_PIN" not in command.upper():
            continue
        match = XDC_PIN.fullmatch(command)
        if not match:
            raise ValueError(f"Cannot verify pin assignment on XDC line {number}")
        fields = match[1].upper().split()
        props = dict(zip(fields[::2], fields[1::2]))
        port, ball = match[2] or match[3], props["PACKAGE_PIN"]
        if port in pins or ball in balls:
            raise ValueError(f"Duplicate XDC assignment on line {number}: {port} / {ball}")
        if ball == "R14" or re.search(r"(?<![A-Z0-9])(?:J_)?J3[-_](?:RISER_)?(?:37|54)(?!\d)", line, re.I):
            raise ValueError(f"Reserved J3 pin on XDC line {number}")
        pins[port] = props
        balls.add(ball)
    return pins


def ad7606_port(signal):
    if signal in ("DB17_DB1", "DB16_DB0"):
        return f"ad7606_db[{15 if signal == 'DB17_DB1' else 14}]"
    if re.fullmatch(r"DB(?:[2-9]|1[0-5])", signal):
        return f"ad7606_db[{int(signal[2:]) - 2}]"
    if re.fullmatch(r"OS[0-2]", signal):
        return f"ad7606_os[{signal[2]}]"
    controls = {"STBY": "stby_n", "RESET": "reset", "RD_N_SCLK": "rd_n", "WR_N": "wr_n",
                "CS_N": "cs_n", "CONVST": "convst", "BUSY": "busy", "FRSTDATA": "frstdata"}
    return "ad7606_" + controls[signal]


def main():
    board = json.loads((ROOT / "reference/R29C_Gerber回读验证.json").read_text(encoding="utf-8"))
    pins = read_xdc(ROOT / "constraints/davinci_adc_pi_loop.xdc")
    j2, j3 = board["j2XdcChecks"], board["j3Ad7606Checks"]
    if set(board["ncJ3Pins"]) != {37, 54} or board["anchorPads"]["J_J3_RISER_54"]["connectedPadCount"] != 1:
        raise ValueError("J3 no-connect evidence differs from the R29C readback")
    for header, rows, numbers in (("J2", j2, set(range(3, 53))),
                                  ("J3", j3, set(range(19, 47)) - {37})):
        if len(rows) != len(numbers) or {r["pin"] for r in rows} != {f"J_{header}_RISER_{n}" for n in numbers}:
            raise ValueError(f"Incomplete or duplicate {header} connector pads")
        ports = set()
        for row in rows:
            port = row["rtlPort"] if header == "J2" else ad7606_port(row["signal"])
            props = pins.get(port, {})
            if port in ports or props.get("PACKAGE_PIN") != row["fpgaBall"] or props.get("IOSTANDARD") != "LVCMOS33":
                raise ValueError(f"{row['pin']} expects {port} on {row['fpgaBall']} LVCMOS33, found {props}")
            if header == "J3" and row["signal"] not in ("BUSY", "FRSTDATA"):
                if (props.get("DRIVE"), props.get("SLEW")) != ("8", "SLOW"):
                    raise ValueError(f"Incorrect output drive/slew for {port}")
            ports.add(port)
        prefixes = ("adc_", "da1_", "da2_") if header == "J2" else ("ad7606_",)
        if ports != {p for p in pins if p.startswith(prefixes)}:
            raise ValueError(f"XDC contains unmapped {header} converter ports")
    print("R29C_PIN_CHECK_PASS J2=50 J3_AD7606=27 J3-37/J3-54 unused")


if __name__ == "__main__":
    main()
