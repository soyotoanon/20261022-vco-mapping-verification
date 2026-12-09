"""Headless R29M17 -> R29M18 revision. Run with CadQuery 2.6.1."""
from pathlib import Path
import hashlib
import itertools
import json
import tempfile
import zipfile

import cadquery as cq

ROOT = Path(__file__).resolve().parent
CLEARANCE = 0.05
FLOOR = '01_BASE_FLOOR_3MM'
RIM = '02_BASE_LOCATING_RIM_5MM'
FRONT = '03_FRONT_WALL_3MM'
REAR = '04_REAR_WALL_3MM'
LOWER = '05_LEFT_WALL_3MM'
UPPER = '05B_LEFT_UPPER_LOCKING_STRIP_3MM'
RIGHT = '06_RIGHT_WALL_3MM'
LID = '07_SLIDE_LOCK_LID_2MM'
PANELS = [FLOOR, RIM, FRONT, REAR, LOWER, UPPER, RIGHT, LID]
BOTTOM, FLOOR_TOP, RIM_TOP = -11.4, -8.4, -3.4
LID_BOTTOM, LID_TOP = 42.75, 44.75
SEAM_BOTTOM, SEAM_TOP = 27.6, 29.95


def box(x0, y0, z0, x1, y1, z1):
    return cq.Solid.makeBox(x1-x0, y1-y0, z1-z0, cq.Vector(x0, y0, z0))


def rect_box(r, z0, z1):
    return box(r[0], r[1], z0, r[2], r[3], z1)


def expand(r, gap):
    return [r[0]-gap, r[1]-gap, r[2]+gap, r[3]+gap]


def shrink_slot(shape, male, z0, z1):
    # Add only the old-to-new slot boundary strips; preserve the surrounding panel.
    ring = rect_box(expand(male, .1), z0, z1).cut(
        rect_box(expand(male, CLEARANCE), z0-.01, z1+.01))
    return shape.fuse(ring).clean()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def bounds(q):
    b = q.BoundingBox()
    return [b.xmin, b.ymin, b.zmin, b.xmax, b.ymax, b.zmax]


def rotate(q, wall, inverse=False):
    if not inverse:
        if wall in ('front', 'rear'):
            q = q.rotate((0,0,0), (1,0,0), -90)
            if wall == 'rear': q = q.rotate((0,0,0), (0,1,0), 180)
        elif wall == 'side':
            q = q.rotate((0,0,0), (0,0,1), -90).rotate((0,0,0), (1,0,0), -90)
    else:
        if wall in ('front', 'rear'):
            if wall == 'rear': q = q.rotate((0,0,0), (0,1,0), -180)
            q = q.rotate((0,0,0), (1,0,0), 90)
        elif wall == 'side':
            q = q.rotate((0,0,0), (1,0,0), 90).rotate((0,0,0), (0,0,1), 90)
    return q


def boundary(shape, point, axis, nominal):
    # Locate the actual solid/void transition, independently of STEP entity layout.
    lo, hi = nominal-.025, nominal+.025
    def inside(v):
        p = list(point); p[axis] = v
        return shape.isInside(tuple(p), 1e-8)
    left = inside(lo)
    assert left != inside(hi), ('missing slot boundary', point, axis, nominal)
    for _ in range(30):
        mid = (lo+hi)/2
        if inside(mid) == left: lo = mid
        else: hi = mid
    return (lo+hi)/2


def slot_measure(shape, male, z):
    x0, y0, x1, y1 = male
    c = [(x0+x1)/2, (y0+y1)/2, z]
    expected = expand(male, CLEARANCE)
    a = [boundary(shape, c, ax, n) for ax, n in zip((0,1,0,1), expected)]
    gaps = [x0-a[0], y0-a[1], a[2]-x1, a[3]-y1]
    assert all(abs(g-CLEARANCE) < 2e-6 for g in gaps), gaps
    return dict(male_mm=[x1-x0, y1-y0], slot_mm=[a[2]-a[0], a[3]-a[1]], gaps_mm=gaps)


def verify(parts, meta):
    result = {}
    for name, q in parts.items():
        assert q.isValid() and len(q.Solids()) == 1, name
    for a, b in itertools.combinations(PANELS, 2):
        overlap = parts[a].intersect(parts[b]).Volume()
        assert overlap < 1e-5, (a, b, overlap)
    result['bottom_wall_slots'] = [slot_measure(parts[FLOOR], r['maleBounds'], -10.) for r in meta['base_slots']]
    result['base_key_slots'] = [slot_measure(parts[FLOOR], r['maleBounds'], -10.) for r in meta['base_keys']]
    result['lid_slots'] = [slot_measure(parts[LID], r['maleBounds'], 43.6) for r in meta['lid_slots']]
    # The open right rail has only an outside wall and its front end remaining.
    x = boundary(parts[RIM], [130.05,60.,-5.], 0, 130.05)
    y = boundary(parts[RIM], [128.5,39.10,-5.], 1, 39.10)
    assert abs(x-130.-CLEARANCE) < 2e-6 and abs(39.15-y-CLEARANCE) < 2e-6
    result['open_right_rail_gaps_mm'] = [x-130., 39.15-y]
    result['seam_tongues'] = []
    for r in meta['seam_tongues']:
        y = r['centerY']
        left = boundary(parts[UPPER], [-5.5,y,29.4], 1, y-1.55)
        right = boundary(parts[UPPER], [-5.5,y,29.4], 1, y+1.55)
        tip = boundary(parts[LOWER], [-5.5,y,SEAM_TOP], 2, SEAM_TOP)
        roof = boundary(parts[UPPER], [-5.5,y,SEAM_TOP], 2, SEAM_TOP)
        assert abs(roof-tip) < 2e-6 and abs(right-left-3.1) < 2e-6
        result['seam_tongues'].append(dict(center_y_mm=y, male_width_mm=3., slot_width_mm=right-left,
            side_gaps_mm=[y-1.5-left, right-y-1.5], tip_gap_mm=roof-tip,
            engaged_length_mm=tip-SEAM_BOTTOM, slot_depth_mm=roof-SEAM_BOTTOM))
    result['valid_single_solids'] = len(parts)
    result['pairwise_interference_check'] = 'passed; zero-volume face contact permitted'
    return result


def main():
    source = ROOT/'source_R29M17.zip'
    with zipfile.ZipFile(source) as z, tempfile.TemporaryDirectory() as tmp:
        meta = json.loads(z.read('index.json'))
        old = {}
        for row in meta['parts']:
            data = z.read(row['file'])
            assert hashlib.sha256(data).hexdigest() == row['sha256']
            path = Path(tmp)/row['file']; path.write_bytes(data)
            old[row['name']] = cq.Shape.importBrep(str(path))
    removed = [n for n in old if '_GLUE_' in n]
    assert len(old) == 16 and len(removed) == 8
    p = {n: old[n] for n in PANELS}
    for r in meta['base_slots']:
        p[FLOOR] = shrink_slot(p[FLOOR], r['maleBounds'], BOTTOM, FLOOR_TOP)
        # The middle/rear right slots merge into the continuous open rail.
        if not (r['wall'] == 'right' and r['axis'] > 39.15):
            p[RIM] = shrink_slot(p[RIM], r['maleBounds'], FLOOR_TOP, RIM_TOP)
    for r in meta['base_keys']:
        p[FLOOR] = shrink_slot(p[FLOOR], r['maleBounds'], BOTTOM, FLOOR_TOP)
    # Tighten the exposed side and ends of the open receiver, leaving its inner opening.
    rail_ring = box(126.95,39.05,FLOOR_TOP,130.1,94.6,RIM_TOP).cut(
        box(126.94,39.10,FLOOR_TOP-.01,130.05,94.55,RIM_TOP+.01))
    p[RIM] = p[RIM].fuse(rail_ring).clean()
    for r in meta['lid_slots']:
        p[LID] = shrink_slot(p[LID], r['maleBounds'], LID_BOTTOM, LID_TOP)
    for r in meta['seam_tongues']:
        y = r['centerY']
        strip = box(-7.,y-1.6,SEAM_BOTTOM,-4.,y+1.6,SEAM_TOP).cut(
            box(-7.01,y-1.55,SEAM_BOTTOM-.01,-3.99,y+1.55,SEAM_TOP+.01))
        p[UPPER] = p[UPPER].fuse(strip).clean()
        p[LOWER] = p[LOWER].fuse(box(-7.,y-1.5,29.79,-4.,y+1.5,SEAM_TOP)).clean()
    checks = verify(p, meta)
    print('Geometry: 8 supports removed, 0.05 mm per side, 0 mm seam tip gap.', flush=True)
    for n in (FRONT, REAR, RIGHT):
        assert p[n] is old[n]
    part_dir = ROOT/'parts'; part_dir.mkdir(exist_ok=True)
    specs = [(FLOOR,'01_底板_3mm','bottom'), (RIM,'02_底座定位框_一体四榫','bottom'),
             (FRONT,'03_前侧板_3mm','front'), (REAR,'04_后侧板_3mm','rear'),
             (LOWER,'05_左侧下板_无托块_满深榫','side'), (UPPER,'06_左侧上板_无托块','side'),
             (RIGHT,'07_右侧板_3mm','side'), (LID,'08_顶盖_PID_2mm','top')]
    restored, files = {}, []
    for n, title, wall in specs:
        turned = rotate(p[n], wall); origin = bounds(turned)[:3]
        flat = turned.translate(tuple(-v for v in origin))
        path = part_dir/('R29M18_'+title+'.step')
        cq.exporters.export(flat, str(path))
        reread = cq.importers.importStep(str(path)).val()
        assert reread.isValid() and len(reread.Solids()) == 1
        back = rotate(reread.translate(tuple(origin)), wall, inverse=True)
        diff = back.cut(p[n]).Volume()+p[n].cut(back).Volume()
        assert diff < 1e-5, (n, diff)
        restored[n] = back
        files.append(dict(file='parts/'+path.name, sha256=sha(path), solids=1, volume_mm3=reread.Volume()))
    readback = verify(restored, meta)
    print('All 8 exported STEP files reloaded: geometry and mating dimensions passed.', flush=True)
    assembly = cq.Assembly(name='R29M18_ACRYLIC_ENCLOSURE')
    for n in PANELS: assembly.add(p[n], name=n, color=cq.Color(.48,.68,.76,1.))
    assembly_path = ROOT/'R29M18_外壳总装.step'
    assembly.export(str(assembly_path), exportType='STEP')
    loaded = cq.importers.importStep(str(assembly_path)).val()
    assert loaded.isValid() and len(loaded.Solids()) == 8
    assert abs(loaded.Volume()-sum(q.Volume() for q in p.values())) < 1e-5
    archive = ROOT/'R29M18_亚克力8件_STEP.zip'
    with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
        for row in files: z.write(ROOT/row['file'], Path(row['file']).name)
    with zipfile.ZipFile(archive) as z: assert len(z.namelist()) == 8 and z.testzip() is None
    report = dict(revision='R29M18', based_on='R29M17', date='2026-12-09', units='mm',
        source_sha256=sha(source), removed_supports=removed, physical_part_count=8,
        per_side_clearance_mm=CLEARANCE, seam_tip_gap_mm=0., seam_engagement_mm=2.35,
        fpga_seat_per_side_mm=.25, lid_tip_inset_mm=.2, bottom_tip_inset_mm=.32,
        geometry_checks=checks, step_readback_checks=readback, files=files,
        assembly_sha256=sha(assembly_path), package_sha256=sha(archive),
        verification_scope='Headless CAD geometry and STEP readback only; no physical fit measurement.')
    (ROOT/'validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n', encoding='utf-8')
    print('R29M18_COMPLETE', archive, flush=True)


if __name__ == '__main__':
    main()
