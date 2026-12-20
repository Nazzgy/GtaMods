"""Summarize one disposable CarryLab trial without exporting world coordinates."""
import math

from local_telemetry import BOOT, RELOAD

DRIVES = ("trunk-drive", "drive-wake")
SCENARIOS = (*DRIVES, "carry", "trunk", "trunk-cycle", "passenger", "front-seat")
PREFIX = "[INFO] [CarryLab] "
PHASES = ("approach", "ko", "wake", "return", "second", "pickup", "carry", "release", "recovery")


def script_text(scenario):
    """Fixed process-local controller replay. A distinct idle pulse selects each route."""
    strength = {"carry": "0.65", "trunk": "0.83", "trunk-cycle": "0.83", "passenger": "0.99", "front-seat": "0.75"}["trunk" if scenario in DRIVES else scenario]
    stop, pickup = ("135.2", "136") if scenario == "carry" else ("134.9", "137")
    steps = (f"96.6s stick l {strength} 0\n96.8s stick l 0 0\n"
             "99s stick l -0.75 0\n102s stick l 0 0\n"
             "105s stick l -0.39 0.78\n105.7s stick l 0 0\n"
             f"134.2s stick l 0 0.65\n{stop}s stick l 0 0\n{pickup}s press Y 1600\n"
             "143s stick l 0 0.65\n145s stick l -0.65 0\n147s stick l 0 0\n")
    if scenario == "carry":
        return steps + "149s press X 1500\n"
    if scenario in ("trunk", "trunk-cycle", *DRIVES):
        steps += ("154s stick l -0.62 -0.42\n155.2s stick l 0 0\n"
                  "159s press Y 1600\n164s press X 180\n")
        if scenario in DRIVES:
            side = "-0.80" if scenario == "trunk-drive" else "0.80"
            return steps + f"170s press Y 250\n172s stick l {side} 0\n173s stick l 0 0\n"
        if scenario == "trunk-cycle":
            steps += "170s press Y 250\n174s press Y 250\n177s press X 200\n"
        return steps
    return steps + ("154s stick l 0 -0.50\n154.6s stick l 0 0\n"
                    "159s press Y 1600\n168s stick l -0.62 0\n169.2s stick l 0 0\n"
                    "172s press Y 1600\n")


def _linked(sample):
    return any(sample[k] == "true" for k in ("link", "carrier", "held"))


def inspect(text, scenario="carry"):
    """Report gameplay signals separately. Recorded motion still needs visual review."""
    lines = text.splitlines()
    events = [line[len(PREFIX):] for line in lines if line.startswith(PREFIX)]
    if not events:
        return {"status": "waiting"}
    restarted = sum(s.startswith(BOOT) for s in lines) != 1 or any(
        RELOAD.search(s) and "carrylab" in s.lower() for s in lines)
    if (restarted or events.count("armed") != 1 or events.count("start") > 1 or
            lines.index(PREFIX + events[0]) < next(i for i, line in enumerate(lines) if line.startswith(BOOT))):
        return {"status": "interrupted"}
    ends = [e for e in events if e.startswith("end ")]
    if ends != ["end sequence complete"]:
        return {"status": "aborted" if ends else "waiting"}
    samples = {p: [] for p in PHASES}
    last, index = -1, -1
    try:
        if events[0] != "armed" or events[-1] != ends[0] or events.count("start") != 1:
            raise ValueError
        for event in events[events.index("start") + 1:]:
            if not event.startswith("t="):
                continue
            stamp, phase, *data = event.split()
            t = float(stamp[2:])
            fields = dict(item.split("=", 1) for item in data)
            current = PHASES.index(phase)
            if current not in (index, index + 1) or not last < t < 150 or int(fields["hp"]) <= 0:
                raise ValueError
            if any(fields[k] not in ("true", "false") for k in ("ko", "rag", "link", "carrier", "held")):
                raise ValueError
            x, y = map(float, fields.pop("xy").split(","))
            yaw = float(fields["yaw"])
            if not all(map(math.isfinite, (x, y, yaw))):
                raise ValueError
            last, index = t, current
            samples[phase].append(dict(fields, point=(x, y), heading=yaw))
        if not all(samples.values()):
            raise ValueError
        carried = samples["carry"]
        origin = carried[0]
        motion = max(math.dist(origin["point"], s["point"]) for s in carried)
        turn = max(abs(math.remainder(s["heading"] - origin["heading"], math.tau)) for s in carried)
        wake = samples["wake"][-3:]
        clear = all(s["ko"] == s["rag"] == "false" for s in wake)
        linked = sum(_linked(s) for s in carried)
        after = samples["recovery"]
        free = not any(_linked(s) for s in (after if scenario == "carry" else after[-3:]))
        second_ko = any(s["ko"] == "true" for s in samples["second"])
        ko = any(s["ko"] == s["rag"] == "true" for s in samples["ko"])
        signals = ko and clear and second_ko and len(carried) >= 6 and linked == len(carried)
        signals = signals and motion >= 0.5 and turn >= 0.35
        report = {"status": "recorded", "signals_passed": signals and free, "ko_flag": ko,
                "wake_clear": clear, "second_ko": second_ko, "forced_cleanup": "wake fallback" in events,
                "carry_samples": len(carried), "linked_samples": linked,
                "max_travel": round(motion, 2), "turn_degrees": round(math.degrees(turn), 1),
                "unlinked": free}
    except (ValueError, KeyError, OverflowError):
        return {"status": "incomplete"}
    if scenario != "carry":
        try:
            report["vehicle"] = vehicle_result(events, scenario)
            if scenario in DRIVES:
                report["drive"] = drive_result(events, scenario)
                signals = signals and report["drive"]["confirmed"]
        except (ValueError, KeyError, OverflowError):
            return {"status": "incomplete"}
        report["signals_passed"] = signals and report["vehicle"]["confirmed"]
    return report


def vehicle_result(events, scenario):
    """Match NPC location to the same sedan and time. Ignore an open lid on its own."""
    route = "trunk" if scenario in ("trunk-cycle", *DRIVES) else scenario
    closed = reopened = False
    retrieved = 0
    matched = events.count("route " + route) == 1 and events.count("matched Stanier G2") == 1
    seats, states = set(), []
    links = {}
    count = trunk = passenger = player_in = 0
    lid = front = rear = 0.0
    expected = {"front-seat": "0", "passenger": "2"}.get(scenario)
    target_seat_samples = 0
    previous = -1
    for event in events:
        if event.startswith("t="):
            stamp, _, *values = event.split()
            links[stamp[2:]] = _linked(dict(s.split("=", 1) for s in values))
        if not event.startswith("car t="):
            continue
        row = dict(item.split("=", 1) for item in event.split()[1:])
        t = float(row["t"])
        x, y, z = map(float, row["npc"].split(","))
        angles = [float(row[key]) for key in ("lid", "front", "rear")]
        if not (previous < t < 150 and all(map(math.isfinite, (x, y, z, *angles)))):
            raise ValueError
        previous = t
        count += 1
        lid, front, rear = map(max, (lid, front, rear), angles)
        if any(row[key] not in ("true", "false") for key in ("playerIn", "attached", "parent")):
            raise ValueError
        player_in += row["playerIn"] == "true"
        carried = links[row["t"]]
        seated = row["seat"] in ("0", "1", "2")
        if row["seat"] not in ("-1", "0", "1", "2", "none"):
            raise ValueError
        if seated:
            seats.add(row["seat"])
        attached = row["attached"] == "true" or row["parent"] == "true"
        stored = attached and row["seat"] == "none" and abs(x) < 1.3 and -3.2 < y < -0.8
        if not carried:
            trunk += stored
            passenger += seated
            target_seat_samples += row["seat"] == expected
        state = "held" if carried else "trunk" if stored else "seat" if seated else "free"
        if state == "trunk":
            if trunk >= 3 and angles[0] < 0.1:
                closed = True
            if closed and angles[0] > 0.9:
                reopened = True
        if reopened and carried and not attached:
            retrieved += 1
        if not states or states[-1] != state:
            states.append(state)
    confirmed = target_seat_samples >= 3 if expected is not None else trunk >= 3
    if scenario == "trunk-cycle":
        confirmed = confirmed and retrieved >= 3
    return {"scenario": scenario, "matched": matched, "samples": count,
            "closed_loaded": closed, "reopened_loaded": reopened, "retrieved_samples": retrieved,
            "passenger_seats": sorted(seats), "trunk_samples": trunk, "seat_samples": passenger,
            "expected_seat": expected, "target_seat_samples": target_seat_samples,
            "player_in_samples": player_in, "states": states, "max_open": [lid, front, rear],
            "confirmed": matched and confirmed}


def drive_result(events, scenario):
    """Match lid, location, consciousness and driver samples on the same tick."""
    mode = "request" if scenario == "drive-wake" else "natural"
    ticks, cars, ride = {}, {}, []
    request = None
    eligible = False
    for event in events:
        if event.startswith("wake requested t="):
            if request is not None or mode != "request":
                raise ValueError
            request = float(event.split("=")[-1])
            eligible = len(ride) >= 3 and request == ride[-1]["t"] and all(
                s["inside"] and s["moving"] and s["ko"] and s["speed"] >= 6 for s in ride[-3:])
        elif event.startswith(("t=", "car t=", "ride t=")):
            fields = dict(p.split("=", 1) for p in event.split() if "=" in p)
            stamp = float(fields["t"])
            if event.startswith("t="):
                ticks[stamp] = fields
            elif event.startswith("car "):
                cars[stamp] = fields
            else:
                s, car = ticks[stamp], cars[stamp]
                speed = float(fields["speed"])
                x, y = map(float, fields["carxy"].split(","))
                if any(fields[k] not in ("true", "false") for k in ("stored", "driver", "flee", "running")):
                    raise ValueError
                if not all(map(math.isfinite, (speed, x, y))) or speed < 0:
                    raise ValueError
                if ride and not 0 < stamp - ride[-1]["t"] <= 1.5:
                    raise ValueError
                moving = speed > 1 and fields["driver"] == "true"
                closed = float(car["lid"]) < 0.08
                attached = car["attached"] == "true" or car["parent"] == "true"
                inside = attached and closed and fields["stored"] == "true" and car["seat"] == "none"
                ride.append(dict(t=stamp, speed=speed, xy=(x, y), moving=moving, inside=inside,
                                 ko=s["ko"] == "true", hp=int(s["hp"]), state=int(s["state"]),
                                 flee=fields["flee"] == "true", running=fields["running"] == "true",
                                 lid=float(car["lid"]), attached=attached))
    moving = [s for s in ride if s["inside"] and s["moving"]]
    if not moving:
        return {"confirmed": False, "moving_samples": 0}
    start = moving[0]
    later = [s for s in ride if s["t"] >= start["t"]]
    travel = max(math.dist(start["xy"], s["xy"]) for s in moving)
    awake = next((s for s in later if not s["ko"]), None)
    matched = events.count("drive mode " + mode) == 1
    path = sum(math.dist(a["xy"], b["xy"]) for a, b in zip(later, later[1:]))
    wake_moving = bool(awake and awake["moving"] and awake["inside"])
    after_wake = [s for s in later if awake and s["t"] >= awake["t"]]
    confirmed = matched and len(moving) >= 3 and travel > 2 and start["ko"]
    if mode == "request":
        confirmed = confirmed and eligible and request is not None and wake_moving and awake["t"] > request
    return {"confirmed": confirmed, "mode": mode, "moving_samples": len(moving),
            "max_displacement": round(travel, 2), "max_speed": max(s["speed"] for s in moving),
            "first_motion_s": start["t"], "last_observation_s": later[-1]["t"],
            "requested_wake_s": request, "first_ko_clear_s": awake["t"] if awake else None,
            "wake_in_motion": wake_moving, "sampled_path": round(path, 2),
            "post_wake_samples": len(after_wake),
            "post_wake_moving_samples": sum(s["moving"] for s in after_wake),
            "post_wake_ko_samples": sum(s["ko"] for s in after_wake),
            "post_wake_flee_samples": sum(s["flee"] for s in after_wake),
            "post_wake_inside_samples": sum(s["inside"] for s in after_wake),
            "wake_speed": awake["speed"] if awake else None,
            "wake_hp": awake["hp"] if awake else None, "running_samples": sum(s["running"] for s in later),
            "post_wake_seconds": round(later[-1]["t"] - awake["t"], 1) if awake else None,
            "flee_samples": sum(s["flee"] for s in later),
            "detached_samples": sum(not s["attached"] for s in later),
            "max_lid_open": max(s["lid"] for s in later), "last_hp": later[-1]["hp"],
            "carry_states": sorted({s["state"] for s in later})}
