#!/usr/bin/env python3
"""Procedural 8-direction pixel soldier atlas for Ember of Kingdoms P0.
Frame index = ((((faction*6+type)*3+variant)*8+dir)*12+pose)
types: 0 sword&shield, 1 spear, 2 archer, 3 crossbow, 4 light cav/wolf rider,
5 heavy cav/heavy wolf rider. dirs: 0 front,1 front-right,2 right,
3 back-right,4 back,5 back-left,6 left,7 front-left (relative to camera).
poses: 0 idle 1 walk1 2 walk2 3 run1 4 run2 5 ready/aim 6 slash_h/release
       7 thrust/draw 8 block 9 hit 10 fall 11 dead
Cell 24x32, atlas 48x36 cells = 1152x1152.
"""
from PIL import Image, ImageDraw
import os

CELL_W, CELL_H, COLS = 24, 32, 48
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "atlases", "soldiers.png")

OUTLINE = (38, 34, 30, 255)
SKIN = [(172, 130, 98, 255), (152, 110, 78, 255), (186, 146, 112, 255)]
ORC_SKIN = [(104, 114, 74, 255), (88, 100, 64, 255), (118, 120, 80, 255)]
ORC_SKIN_D = [(78, 88, 54, 255), (66, 76, 46, 255), (92, 94, 60, 255)]
STEEL = (100, 108, 118, 255); STEEL_D = (72, 79, 88, 255); STEEL_L = (130, 138, 146, 255)
MAIL = (92, 98, 106, 255); MAIL_D = (66, 71, 79, 255)
IRON = (78, 74, 70, 255); IRON_D = (54, 50, 47, 255); IRON_L = (104, 99, 92, 255)
BONE = (198, 184, 150, 255); BONE_D = (162, 148, 116, 255)
HIDE = (88, 68, 48, 255); HIDE_D = (62, 46, 32, 255); FUR = (58, 48, 38, 255)
LEATHER = (110, 82, 58, 255); LEATHER_D = (80, 58, 40, 255)
WOOD = (122, 94, 62, 255); WOOD_D = (90, 68, 44, 255)
BLADE = (164, 172, 180, 255); BLADE_L = (182, 188, 192, 255); BLADE_D = (122, 130, 140, 255)
# faction: cloth, cloth_dark, accent, shield_face
FACTIONS = [
    ((60, 76, 98, 255), (42, 54, 72, 255), (170, 150, 104, 255), (56, 72, 94, 255)),   # humans: deep steel grey-blue
    ((76, 62, 42, 255), (52, 42, 30, 255), (198, 184, 150, 255), (82, 50, 36, 255)),   # orcs: hide/olive, bone accent, dark rust shield
]
VAR_SHADE = [0, -9, 8]

def shade(c, d):
    return (max(0, min(255, c[0] + d)), max(0, min(255, c[1] + d)), max(0, min(255, c[2] + d)), 255)

class Canvas:
    def __init__(self):
        self.img = Image.new("RGBA", (CELL_W, CELL_H), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)
    def px(self, x, y, c):
        if 0 <= x < CELL_W and 0 <= y < CELL_H:
            self.img.putpixel((int(x), int(y)), c)
    def rect(self, x0, y0, x1, y1, c):
        self.d.rectangle([x0, y0, x1, y1], fill=c)
    def line(self, x0, y0, x1, y1, c, w=1):
        self.d.line([x0, y0, x1, y1], fill=c, width=w)
    def poly(self, pts, c):
        self.d.polygon(pts, fill=c)

def draw_soldier(faction, typ, variant, direction, pose):
    if typ >= 4:
        return draw_cavalry(faction, typ, variant, direction, pose)
    mirror = direction in (5, 6, 7)
    d = {5: 3, 6: 2, 7: 1}.get(direction, direction)  # canonical 0..4
    cloth, cloth_d, accent, shield_face = FACTIONS[faction]
    cloth = shade(cloth, VAR_SHADE[variant]); cloth_d = shade(cloth_d, VAR_SHADE[variant])
    shield_face = shade(shield_face, VAR_SHADE[variant])
    orc = faction == 1
    skin = ORC_SKIN[variant] if orc else SKIN[variant]
    skin_d = ORC_SKIN_D[variant] if orc else shade(skin, -26)
    cv = Canvas()

    if pose == 11:  # dead, lying
        y = 27
        cv.rect(4, y + 1, 9, y + 3, cloth_d)            # legs
        cv.rect(4, y + 3, 6, y + 4, LEATHER_D)          # boots
        cv.rect(9, y, 16 if orc else 15, y + 3, cloth)  # torso (orc broader)
        cv.rect(9, y, 15, y, shade(cloth, 18))
        cv.rect(16, y + 1, 19, y + 3, skin)             # head
        cv.rect(16, y, 19, y, BONE_D if orc else STEEL_D)  # helmet rim / bone cap
        cv.rect(11, y + 4, 15, y + 4, skin)             # arm flung
        if typ == 0:
            cv.poly([(8, y - 3), (13, y - 3), (12, y), (9, y)], shield_face)
            cv.line(17, y + 5, 21, y + 5, BLADE)
        elif typ == 1:
            cv.line(3, y + 5, 20, y + 6, WOOD)
            cv.px(21, y + 6, BLADE)
        elif typ == 3:
            cv.line(13, y + 4, 20, y + 4, WOOD_D, 2); cv.line(18, y + 1, 18, y + 7, WOOD_D, 2)
        else:
            cv.line(14, y - 2, 18, y + 3, WOOD_D); cv.line(14, y - 2, 15, y + 3, accent)
        cv.rect(10, y + 2, 12, y + 2, (120, 44, 38, 255))  # blood stain, muted
        return flip(cv.img) if mirror else cv.img

    # view parameters
    front = d in (0, 1); back = d in (3, 4); profile = d == 2
    torso_half = {0: 4, 1: 4, 2: 2, 3: 4, 4: 4}[d] + (1 if orc else 0)  # orc: broad shoulders
    cx = 12
    lean = 0
    crouch = 0
    if pose in (3, 4): lean = 1 if profile else 0
    if pose == 5: crouch = 1
    if pose == 9: lean = -1 if profile else 0
    if pose == 10: crouch = 3; lean = -2 if profile else 0
    if orc:
        crouch += 1           # permanent hunch
        if profile: lean += 2  # head thrust forward
    hy = 3 + crouch + (1 if orc else 0)  # head top (orc head sits low between shoulders)
    ty = 11 + crouch          # torso top
    by = 19 + crouch          # belt
    hip_y = 20 + crouch
    ground = 30
    hx = cx + lean
    tx = cx + lean

    # ---- legs ----
    # (foot_dx, foot_y, knee_dx) per leg
    legL, legR = (-2, ground, -2), (2, ground, 2)
    if profile:
        legL, legR = (-1, ground, -1), (1, ground, 1)
    if pose == 1: legL, legR = (-3, ground - 1, -3), (3, ground, 2)
    if pose == 2: legL, legR = (-3, ground, -2), (3, ground - 1, 3)
    if pose == 3: legL, legR = (-5, ground - 2, -3), (4, ground, 3)
    if pose == 4: legL, legR = (-4, ground, -2), (5, ground - 2, 4)
    if pose == 5: legL, legR = (-4, ground, -4), (4, ground, 4)
    if pose == 8: legL, legR = (-3, ground, -3), (3, ground, 3)
    if pose == 10: legL, legR = (-4, ground, -5), (2, ground - 1, 0)
    if orc:
        legL = (legL[0] - 1, legL[1], legL[2] - 1); legR = (legR[0] + 1, legR[1], legR[2] + 1)
    trouser = HIDE_D if orc else shade(cloth_d, 4)
    for (fdx, fy, kdx) in (legL, legR):
        hipx = cx + (fdx // 2)
        kneex, kneey = cx + kdx, (hip_y + fy) // 2
        cv.line(hipx, hip_y, kneex, kneey, trouser, 2)
        cv.line(kneex, kneey, cx + fdx, fy - 1, skin_d if orc else shade(trouser, -8), 2 if orc else 2)
        cv.rect(cx + fdx - 1, fy - 1, cx + fdx + 1, fy, LEATHER_D)  # boot
    # skirt / tassets
    cv.rect(tx - torso_half - 1, by, tx + torso_half + 1, by + 2, HIDE_D if orc else cloth_d)
    for i in range(-torso_half, torso_half + 1, 2):
        cv.px(tx + i, by + 3, HIDE_D if orc else cloth_d)
        if orc: cv.px(tx + i + 1, by + 4, HIDE_D)  # ragged hide strips

    # ---- back-layer: quiver / cloak / shield on back ----
    if back and orc:
        cv.poly([(tx - torso_half - 1, ty - 1), (tx + torso_half + 1, ty - 1),
                 (tx + torso_half, by + 3), (tx + 2, by + 5), (tx, by + 3),
                 (tx - 2, by + 5), (tx - torso_half, by + 3)], FUR)  # ragged fur pelt
        cv.px(tx - 2, ty + 3, shade(FUR, 22)); cv.px(tx + 3, ty + 5, shade(FUR, 18))
    elif back:
        cv.poly([(tx - torso_half - 1, ty), (tx + torso_half + 1, ty),
                 (tx + torso_half, by + 4), (tx - torso_half, by + 4)], shade(cloth, 2))
        cv.line(tx - torso_half, by + 4, tx + torso_half, by + 4, accent)  # cloak hem trim
    if typ in (2, 3) and not front:
        cv.rect(tx - 4, ty - 1, tx - 2, ty + 6, LEATHER)   # quiver
        cv.px(tx - 3, ty - 3, accent); cv.px(tx - 2, ty - 2, accent)

    # ---- torso ----
    if orc:
        armor = IRON if typ not in (2, 3) else skin_d
        armor_d = IRON_D if typ not in (2, 3) else shade(skin_d, -14)
    else:
        armor = MAIL if typ not in (2, 3) else cloth
        armor_d = MAIL_D if typ not in (2, 3) else cloth_d
    cv.rect(tx - torso_half, ty, tx + torso_half, by, armor)
    cv.rect(tx - torso_half, ty, tx - torso_half + 1, by, armor_d)      # shadow side
    cv.rect(tx + torso_half - 1, ty, tx + torso_half, by, shade(armor, 20))  # lit side
    if orc and typ not in (2, 3):  # crude riveted plate patches, asymmetric
        cv.rect(tx - torso_half + 1, ty + 1, tx - 1, ty + 4, IRON_L)
        cv.rect(tx + 1, ty + 3, tx + torso_half - 1, by - 2, shade(IRON, -12))
        for (rx, ry) in [(tx - torso_half + 1, ty + 1), (tx - 1, ty + 4), (tx + torso_half - 1, ty + 3), (tx + 1, by - 2)]:
            cv.px(rx, ry, BONE_D)
        cv.line(tx - torso_half, ty + 5, tx + torso_half, ty + 2, HIDE_D, 1)  # hide strap
    elif typ not in (2, 3):  # mail rings hint
        for yy in range(ty + 2, by, 2):
            for xx in range(tx - torso_half + 2, tx + torso_half, 2):
                cv.px(xx, yy, armor_d)
    else:
        cv.line(tx - torso_half, ty + 1, tx + torso_half, by - 1, LEATHER, 1)  # strap
    cv.rect(tx - torso_half, by - 1, tx + torso_half, by, LEATHER_D)    # belt
    cv.px(tx, by - 1, accent)                                            # buckle
    if front and typ not in (2, 3) and orc:
        cv.px(tx, ty + 3, BONE); cv.px(tx - 1, ty + 4, BONE_D); cv.px(tx + 1, ty + 4, BONE_D)  # bone totem
    elif front and typ not in (2, 3):
        cv.rect(tx - 2, ty + 1, tx + 2, ty + 4, cloth)                   # tabard chest
        cv.px(tx, ty + 2, accent)
    if back and not orc:
        cv.rect(tx - 2, ty + 1, tx + 2, by - 2, shade(cloth, 10))        # back tabard panel
        cv.rect(tx, ty + 2, tx, ty + 5, accent)                          # faction emblem
        cv.rect(tx - 1, ty + 3, tx + 1, ty + 3, accent)
    # pauldrons
    if orc:
        cv.rect(tx - torso_half - 2, ty - 1, tx - torso_half + 1, ty + 2, IRON_D)
        cv.rect(tx + torso_half - 1, ty - 1, tx + torso_half + 2, ty + 2, IRON)
        cv.px(tx - torso_half - 2, ty - 2, BONE); cv.px(tx + torso_half + 2, ty - 2, BONE)  # shoulder spikes
        cv.px(tx - torso_half - 1, ty - 2, IRON_L); cv.px(tx + torso_half + 1, ty - 2, IRON_L)
    else:
        cv.rect(tx - torso_half - 1, ty, tx - torso_half + 1, ty + 2, STEEL_D if typ not in (2, 3) else cloth_d)
        cv.rect(tx + torso_half - 1, ty, tx + torso_half + 1, ty + 2, STEEL if typ not in (2, 3) else cloth)

    # ---- head ----
    if orc:
        cv.rect(hx - 3, hy + 2, hx + 3, hy + 5, skin)                    # broad skull
        cv.rect(hx - 2, hy + 5, hx + 2, hy + 7, skin_d)                  # heavy jaw
        if not profile:  # pointed ears
            cv.poly([(hx - 3, hy + 3), (hx - 5, hy + 1), (hx - 3, hy + 5)], skin_d)
            cv.poly([(hx + 3, hy + 3), (hx + 5, hy + 1), (hx + 3, hy + 5)], skin_d)
        if front:
            cv.rect(hx - 3, hy + 3, hx + 3, hy + 3, skin_d)              # brow ridge
            cv.px(hx - 2, hy + 4, (196, 120, 52, 255)); cv.px(hx + 2, hy + 4, (196, 120, 52, 255))  # amber eyes
            cv.px(hx - 2, hy + 6, BONE); cv.px(hx + 2, hy + 6, BONE)     # tusks
            cv.px(hx - 2, hy + 5, BONE); cv.px(hx + 2, hy + 5, BONE)
            cv.rect(hx - 1, hy + 6, hx + 1, hy + 6, shade(skin_d, -20))  # mouth
        if profile:
            cv.px(hx + 2, hy + 4, (196, 120, 52, 255))
            cv.rect(hx + 3, hy + 5, hx + 4, hy + 6, skin_d)              # jutting snout/jaw
            cv.px(hx + 4, hy + 4, BONE); cv.px(hx + 4, hy + 5, BONE)     # tusk
            cv.poly([(hx - 3, hy + 3), (hx - 5, hy + 1), (hx - 3, hy + 5)], skin_d)  # ear
        if back:
            cv.rect(hx - 3, hy + 2, hx + 3, hy + 6, skin_d)
    else:
        cv.rect(hx - 2, hy + 2, hx + 2, hy + 6, skin)
        if front:
            cv.px(hx - 1, hy + 4, OUTLINE); cv.px(hx + 1, hy + 4, OUTLINE)  # eyes
            if variant == 1:
                cv.rect(hx - 2, hy + 5, hx + 2, hy + 7, (86, 64, 46, 255))   # beard
        if profile:
            cv.px(hx + 2, hy + 4, OUTLINE)
            cv.px(hx + 3, hy + 5, skin)                                      # nose
    # headgear by variant/type
    if orc and variant == 0:  # iron cap with side horns
        cv.poly([(hx - 3, hy + 3), (hx + 3, hy + 3), (hx + 2, hy), (hx - 2, hy)], IRON)
        cv.rect(hx - 3, hy + 3, hx + 3, hy + 3, IRON_D)
        cv.poly([(hx - 3, hy + 2), (hx - 6, hy - 1), (hx - 3, hy)], BONE_D)
        cv.poly([(hx + 3, hy + 2), (hx + 6, hy - 1), (hx + 3, hy)], BONE_D)
    elif orc and variant == 1:  # bone skull cap + dark mohawk
        cv.poly([(hx - 3, hy + 3), (hx + 3, hy + 3), (hx + 1, hy - 1), (hx - 1, hy - 1)], (138, 126, 100, 255))
        cv.px(hx - 2, hy + 1, shade(BONE_D, -30)); cv.px(hx + 2, hy + 1, shade(BONE_D, -30))
        for i in range(3):
            cv.px(hx, hy - 2 - i, (44, 38, 30, 255)); cv.px(hx - 1, hy - 1 - i, (44, 38, 30, 255))
    elif orc:  # variant 2: spiked war-helm, dark red crest (captain reads bigger)
        cv.poly([(hx - 3, hy + 3), (hx + 3, hy + 3), (hx + 3, hy - 1), (hx - 3, hy - 1)], IRON_D)
        cv.rect(hx - 3, hy - 1, hx + 3, hy - 1, IRON_L)
        cv.px(hx - 3, hy - 3, BONE); cv.px(hx + 3, hy - 3, BONE)
        cv.px(hx - 3, hy - 2, BONE_D); cv.px(hx + 3, hy - 2, BONE_D)
        for i in range(4):
            cv.rect(hx - 1, hy - 2 - i, hx + 1, hy - 2 - i, (96, 34, 28, 255))
    elif typ in (2, 3) and variant == 2:
        cv.poly([(hx - 3, hy + 3), (hx + 3, hy + 3), (hx, hy - 2)], cloth_d)  # hood
        if front: cv.rect(hx - 1, hy + 2, hx + 1, hy + 5, skin)
    elif variant == 0:  # kettle helm
        cv.rect(hx - 3, hy + 2, hx + 3, hy + 2, STEEL_D)
        cv.poly([(hx - 2, hy + 2), (hx + 2, hy + 2), (hx + 1, hy - 1), (hx - 1, hy - 1)], STEEL)
        cv.rect(hx, hy - 1, hx + 1, hy + 1, STEEL_L)
    elif variant == 1:  # nasal helm
        cv.poly([(hx - 2, hy + 3), (hx + 2, hy + 3), (hx + 2, hy), (hx - 2, hy)], STEEL)
        cv.rect(hx - 2, hy, hx + 2, hy, STEEL_L)
        if front: cv.rect(hx, hy + 3, hx, hy + 5, STEEL_D)
        if profile: cv.rect(hx + 2, hy + 3, hx + 2, hy + 5, STEEL_D)
    else:  # cap + plume (captain-ish variant)
        cv.rect(hx - 2, hy + 1, hx + 2, hy + 3, STEEL_D)
        cv.rect(hx - 2, hy + 1, hx + 2, hy + 1, STEEL)
        for i in range(4):
            cv.px(hx - 1 + i // 2, hy - i, accent)
            cv.px(hx - i // 2, hy - i, shade(accent, -25))
    if back and typ not in (2, 3) and not orc:
        cv.rect(hx - 2, hy + 5, hx + 2, hy + 7, MAIL)  # mail coif back

    # ---- arms & weapons ----
    sh_l = (tx - torso_half - 1, ty + 2)   # shield-side shoulder (viewer left)
    sh_r = (tx + torso_half + 1, ty + 2)   # weapon shoulder
    if profile:
        sh_l = (tx, ty + 2); sh_r = (tx + 1, ty + 2)
    sleeve = skin if orc else cloth; sleeve_d = skin_d if orc else cloth_d

    def arm(sh, hand, c):
        if orc:  # long ape arms: fist lands lower, past the grip
            hand = (hand[0], hand[1] + 2)
        ex = (sh[0] + hand[0]) // 2; ey = (sh[1] + hand[1]) // 2 + 1
        w = 3 if orc else 2
        cv.line(sh[0], sh[1], ex, ey, c, w)
        cv.line(ex, ey, hand[0], hand[1], c, w)
        cv.px(hand[0], hand[1], skin)
        if orc:
            cv.px(hand[0] + 1, hand[1], skin_d)

    def shield(cx_s, cy_s, big=True):
        if orc:
            w = 4 if big else 3; h = 9 if big else 7
            cv.poly([(cx_s - w, cy_s + 1), (cx_s - 1, cy_s), (cx_s + w, cy_s + 1),
                     (cx_s + w - 1, cy_s + 3), (cx_s + w, cy_s + 5), (cx_s + w - 2, cy_s + h - 2),
                     (cx_s, cy_s + h), (cx_s - w + 1, cy_s + h - 3), (cx_s - w, cy_s + 4)], shield_face)
            cv.rect(cx_s - w, cy_s + 3, cx_s + w - 1, cy_s + 3, IRON_D)   # iron band
            cv.rect(cx_s, cy_s, cx_s, cy_s + h - 2, IRON_D)
            cv.px(cx_s - w + 1, cy_s - 1, BONE); cv.px(cx_s + w - 1, cy_s - 1, BONE)  # bone spikes
            cv.px(cx_s, cy_s - 1, BONE_D)
            for i in range(3):  # claw-slash war paint, worn
                cv.line(cx_s - 2 + i * 2, cy_s + 5, cx_s - 3 + i * 2, cy_s + 7, BONE_D)
                cv.px(cx_s - 2 + i * 2, cy_s + 6, shield_face)
            cv.px(cx_s, cy_s + 4, IRON_L)
            return
        w = 4 if big else 3; h = 9 if big else 7
        cv.poly([(cx_s - w, cy_s), (cx_s + w, cy_s), (cx_s + w, cy_s + h - 3),
                 (cx_s, cy_s + h), (cx_s - w, cy_s + h - 3)], shield_face)
        cv.poly([(cx_s - w, cy_s), (cx_s - w + 1, cy_s), (cx_s - w + 1, cy_s + h - 3),
                 (cx_s, cy_s + h), (cx_s - w, cy_s + h - 3)], shade(shield_face, -26))
        cv.rect(cx_s - w, cy_s, cx_s + w, cy_s, shade(shield_face, 22))
        if variant == 0:
            cv.rect(cx_s, cy_s + 1, cx_s, cy_s + h - 3, accent)
            cv.rect(cx_s - 2, cy_s + 3, cx_s + 2, cy_s + 3, accent)
        elif variant == 1:
            cv.rect(cx_s - w + 1, cy_s + 3, cx_s + w - 1, cy_s + 4, accent)
        else:
            cv.poly([(cx_s, cy_s + 1), (cx_s + 2, cy_s + 4), (cx_s, cy_s + 7), (cx_s - 2, cy_s + 4)], accent)
        cv.px(cx_s, cy_s + 4, STEEL_L)

    def sword(hand, mode):
        x, y = hand
        if orc:  # jagged cleaver, dark iron
            if mode == "down":
                cv.poly([(x, y), (x + 3, y + 1), (x + 2, y + 4), (x + 3, y + 6), (x + 1, y + 7), (x, y + 4)], IRON_L)
                cv.line(x + 2, y + 1, x + 2, y + 6, BLADE_D)
            elif mode == "raised":
                cv.poly([(x, y), (x + 2, y - 3), (x + 5, y - 6), (x + 6, y - 8), (x + 3, y - 8), (x + 1, y - 4)], IRON_L)
                cv.line(x + 3, y - 4, x + 5, y - 7, BLADE_D)
            elif mode == "slash":
                cv.poly([(x, y), (x + 4, y - 3), (x + 8, y - 3), (x + 9, y - 1), (x + 5, y), (x + 2, y + 1)], IRON_L)
                cv.line(x + 4, y - 3, x + 8, y - 2, BLADE)
                for i in range(5):
                    cv.px(x + 2 + i, y - 6 + (i * i) // 6, (150, 140, 120, 150))
            elif mode == "thrust":
                if profile:
                    cv.poly([(x, y - 1), (x + 7, y - 1), (x + 9, y), (x + 7, y + 1), (x, y + 1)], IRON_L)
                else:
                    cv.poly([(x, y), (x + 4, y + 2), (x + 5, y + 4), (x + 2, y + 4)], IRON_L)
            elif mode == "carry":
                cv.poly([(x, y), (x + 2, y - 3), (x + 4, y - 5), (x + 5, y - 4), (x + 2, y - 1)], IRON_L)
            cv.line(x - 1, y + 1, x + 1, y - 1, HIDE_D)
            return
        if mode == "down":
            cv.line(x, y, x + 1, y + 6, BLADE); cv.line(x - 1, y + 1, x + 2, y + 1, LEATHER_D)
        elif mode == "raised":
            cv.line(x, y, x + 3, y - 7, BLADE); cv.line(x + 3, y - 7, x + 4, y - 8, BLADE_L if False else BLADE)
            cv.line(x - 1, y, x + 1, y + 1, LEATHER_D)
        elif mode == "slash":  # horizontal sweep to the right
            cv.line(x, y, x + 7, y - 2, BLADE, 1); cv.line(x + 5, y - 3, x + 8, y - 2, BLADE_L)
            for i in range(5):  # motion arc, faint steel
                cv.px(x + 2 + i, y - 6 + (i * i) // 6, (170, 178, 186, 160))
            cv.line(x - 1, y + 1, x + 1, y - 1, LEATHER_D)
        elif mode == "thrust":
            if profile:
                cv.line(x, y, x + 8, y, BLADE); cv.px(x + 9, y, BLADE_L)
            else:
                cv.line(x, y, x + 3, y + 3, BLADE); cv.px(x + 4, y + 4, BLADE_L)
            cv.line(x - 1, y - 1, x + 1, y + 1, LEATHER_D)
        elif mode == "carry":
            cv.line(x, y, x + 2, y - 5, BLADE); cv.line(x - 1, y + 1, x + 1, y, LEATHER_D)

    def spear(hand, mode):
        x, y = hand
        if orc:  # thick dark shaft, broad leaf head
            if mode == "upright":
                cv.line(x, y + 8, x + 1, y - 11, WOOD_D, 2)
                cv.poly([(x, y - 11), (x + 2, y - 11), (x + 1, y - 16)], IRON_L)
                cv.px(x, y - 10, BONE_D)
            elif mode in ("couched", "thrust"):
                if profile:
                    x2 = x + (12 if mode == "thrust" else 10)
                    cv.line(x - 6, y + 2, x2, y - 1, WOOD_D, 2)
                    cv.poly([(x2, y - 2), (x2 + 4, y - 1), (x2, y + 1)], IRON_L)
                else:
                    cv.line(x - 3, y + 7, x + 4, y - 6, WOOD_D, 2)
                    cv.poly([(x + 3, y - 6), (x + 6, y - 7), (x + 5, y - 10)], IRON_L)
            elif mode == "sweep":
                cv.line(x - 7, y + 3, x + 8, y - 3, WOOD_D, 2)
                cv.poly([(x + 8, y - 4), (x + 12, y - 4), (x + 9, y - 2)], IRON_L)
            return
        if mode == "upright":
            cv.line(x, y + 8, x + 1, y - 12, WOOD); cv.line(x + 1, y - 12, x + 1, y - 15, BLADE)
        elif mode == "couched":
            if profile:
                cv.line(x - 6, y + 2, x + 9, y - 1, WOOD); cv.line(x + 9, y - 1, x + 12, y - 1, BLADE)
            else:
                cv.line(x - 3, y + 7, x + 4, y - 6, WOOD); cv.line(x + 4, y - 6, x + 5, y - 9, BLADE)
        elif mode == "thrust":
            if profile:
                cv.line(x - 4, y + 1, x + 11, y, WOOD); cv.line(x + 11, y, x + 14, y, BLADE)
            else:
                cv.line(x - 2, y + 6, x + 5, y - 4, WOOD); cv.line(x + 5, y - 4, x + 7, y - 6, BLADE)
        elif mode == "sweep":
            cv.line(x - 7, y + 3, x + 8, y - 3, WOOD); cv.line(x + 8, y - 3, x + 11, y - 4, BLADE)

    def bow(hand, mode):
        x, y = hand
        bow_c = (52, 40, 28, 255) if orc else WOOD_D
        bow_w = 2 if orc else 1
        if mode == "down":
            cv.line(x, y - 7, x - 3, y, bow_c, bow_w); cv.line(x - 3, y, x, y + 8, bow_c, bow_w)
            cv.line(x, y - 7, x, y + 8, (200, 196, 186, 255))
        elif mode in ("aim", "draw", "release"):
            bx = x - 3 if not profile else x + 4
            cv.line(bx, y - 9, bx - 3, y, bow_c, bow_w); cv.line(bx - 3, y, bx, y + 9, bow_c, bow_w)
            if orc: cv.px(bx, y - 10, BONE); cv.px(bx, y + 10, BONE)  # horn tips
            pull = 3 if mode == "draw" else 0
            cv.line(bx, y - 9, bx + pull, y, (200, 196, 186, 255))
            cv.line(bx + pull, y, bx, y + 9, (200, 196, 186, 255))
            if mode in ("aim", "draw"):
                cv.line(bx - 4, y, bx + pull + 2, y, WOOD)
                cv.px(bx - 5, y, BLADE)

    def crossbow(hand, mode):
        x, y = hand
        stock = WOOD_D if not orc else (52, 40, 28, 255)
        if mode == "down":  # carried, prod horizontal: unmistakable T silhouette
            cv.line(x - 1, y - 4, x + 1, y + 6, stock, 2)
            cv.line(x - 5, y - 4, x + 5, y - 4, stock, 2)
            cv.line(x - 5, y - 4, x, y - 1, (200, 196, 186, 255))
            cv.line(x + 5, y - 4, x, y - 1, (200, 196, 186, 255))
            if orc: cv.px(x - 5, y - 5, BONE); cv.px(x + 5, y - 5, BONE)
        elif mode in ("aim", "release"):
            # levelled at shoulder: long stock + wide prod + bolt
            cv.line(x - 4, y + 1, x + 5, y - 1, stock, 3)
            cv.line(x + 4, y - 6, x + 4, y + 5, stock, 2)
            cv.line(x + 3, y - 6, x + 3, y + 5, (200, 196, 186, 255))
            if mode == "aim":
                cv.line(x - 2, y, x + 7, y - 1, WOOD)
                cv.px(x + 8, y - 1, BLADE)
            if orc: cv.px(x + 4, y - 6, BONE); cv.px(x + 4, y + 5, BONE)
        elif mode == "draw":  # reloading: butt down, bent over the stirrup
            cv.line(x, y - 6, x + 2, y + 7, stock, 2)
            cv.line(x - 4, y + 6, x + 6, y + 6, stock, 2)
            cv.line(x - 4, y + 6, x + 1, y + 2, (200, 196, 186, 255))
            cv.line(x + 6, y + 6, x + 1, y + 2, (200, 196, 186, 255))

    # pose -> hand positions & weapon mode
    swing = {1: 1, 2: -1, 3: 2, 4: -2}.get(pose, 0)
    if typ == 0:  # sword & shield
        if pose == 0:
            arm(sh_r, (sh_r[0] + 1, ty + 8), sleeve); sword((sh_r[0] + 1, ty + 8), "down")
            arm(sh_l, (sh_l[0], ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 3)
        elif pose in (1, 2, 3, 4):
            arm(sh_r, (sh_r[0] + swing, ty + 7), sleeve); sword((sh_r[0] + swing, ty + 7), "carry")
            arm(sh_l, (sh_l[0] - swing // 2, ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 3)
        elif pose == 5:
            arm(sh_r, (sh_r[0] + 2, ty + 1), sleeve); sword((sh_r[0] + 2, ty + 1), "raised")
            arm(sh_l, (sh_l[0] + 1, ty + 5), sleeve_d)
            if not back: shield(tx - 2 if not profile else tx + 3, ty + 2)
        elif pose == 6:
            arm(sh_r, (sh_r[0] + 3, ty + 4), sleeve); sword((sh_r[0] + 3, ty + 4), "slash")
            arm(sh_l, (sh_l[0], ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 3)
        elif pose == 7:
            arm(sh_r, (sh_r[0] + 3, ty + 5), sleeve); sword((sh_r[0] + 3, ty + 5), "thrust")
            arm(sh_l, (sh_l[0], ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 3)
        elif pose == 8:
            arm(sh_r, (sh_r[0], ty + 6), sleeve); sword((sh_r[0], ty + 6), "carry")
            arm(sh_l, (tx - 1, ty + 5), sleeve_d)
            if not back: shield(tx if not profile else tx + 4, ty + 1)
            else: shield(tx, ty + 2)
        elif pose in (9, 10):
            arm(sh_r, (sh_r[0] + 2, ty + 2), sleeve); sword((sh_r[0] + 2, ty + 2), "raised")
            arm(sh_l, (sh_l[0] - 2, ty + 3), sleeve_d)
            if not back: shield(sh_l[0] - 2 if not profile else tx + 2, ty + 5)
    elif typ == 1:  # spear + round shield
        if pose in (0, 1, 2, 3, 4):
            arm(sh_r, (sh_r[0] + swing // 2, ty + 6), sleeve)
            spear((sh_r[0] + swing // 2, ty + 6), "upright" if pose == 0 else "couched")
            arm(sh_l, (sh_l[0], ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 4, big=False)
        elif pose == 5:
            arm(sh_r, (sh_r[0] + 1, ty + 6), sleeve); spear((sh_r[0] + 1, ty + 6), "couched")
            arm(sh_l, (sh_l[0] + 1, ty + 5), sleeve_d)
            if not back: shield(tx - 2 if not profile else tx + 3, ty + 3, big=False)
        elif pose == 6:
            arm(sh_r, (sh_r[0] + 2, ty + 5), sleeve); spear((sh_r[0] + 2, ty + 5), "sweep")
            arm(sh_l, (sh_l[0], ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 4, big=False)
        elif pose == 7:
            arm(sh_r, (sh_r[0] + 3, ty + 5), sleeve); spear((sh_r[0] + 3, ty + 5), "thrust")
            arm(sh_l, (sh_l[0], ty + 6), sleeve_d)
            if not back: shield(sh_l[0] - 1 if not profile else tx + 3, ty + 4, big=False)
        elif pose == 8:
            arm(sh_r, (sh_r[0], ty + 6), sleeve); spear((sh_r[0], ty + 6), "couched")
            arm(sh_l, (tx - 1, ty + 5), sleeve_d)
            if not back: shield(tx if not profile else tx + 4, ty + 2, big=False)
            else: shield(tx, ty + 3, big=False)
        elif pose in (9, 10):
            arm(sh_r, (sh_r[0] + 2, ty + 3), sleeve); spear((sh_r[0] + 2, ty + 3), "upright")
            arm(sh_l, (sh_l[0] - 2, ty + 3), sleeve_d)
            if not back: shield(sh_l[0] - 2 if not profile else tx + 2, ty + 6, big=False)
    else:  # archer / crossbow
        if pose in (0, 1, 2, 3, 4):
            arm(sh_l, (sh_l[0] - 1, ty + 7), sleeve_d); (bow if typ == 2 else crossbow)((sh_l[0] - 1, ty + 7), "down")
            arm(sh_r, (sh_r[0] - swing // 2, ty + 7), sleeve)
        elif pose == 5:
            arm(sh_l, (tx - 2 if not profile else tx + 4, ty + 4), sleeve_d)
            (bow if typ == 2 else crossbow)((tx - 2 if not profile else tx + 4, ty + 4), "aim")
            arm(sh_r, (tx + 2, ty + 4), sleeve)
        elif pose == 7:
            arm(sh_l, (tx - 2 if not profile else tx + 4, ty + 4), sleeve_d)
            (bow if typ == 2 else crossbow)((tx - 2 if not profile else tx + 4, ty + 4), "draw")
            arm(sh_r, (tx + 3, ty + 4), sleeve)
        elif pose == 6:
            arm(sh_l, (tx - 2 if not profile else tx + 4, ty + 4), sleeve_d)
            (bow if typ == 2 else crossbow)((tx - 2 if not profile else tx + 4, ty + 4), "release")
            arm(sh_r, (sh_r[0] + 1, ty + 6), sleeve)
        elif pose == 8:
            arm(sh_l, (tx - 1, ty + 3), sleeve_d); (bow if typ == 2 else crossbow)((tx - 1, ty + 3), "aim")
            arm(sh_r, (sh_r[0], ty + 6), sleeve)
        elif pose in (9, 10):
            arm(sh_l, (sh_l[0] - 2, ty + 2), sleeve_d); (bow if typ == 2 else crossbow)((sh_l[0] - 2, ty + 2), "down")
            arm(sh_r, (sh_r[0] + 2, ty + 2), sleeve)

    if back and typ not in (2, 3) and pose != 8:
        shield(tx, ty + 2, big=(typ == 0))  # shield slung on back: faction colour reads from behind

    # subtle dark outline: darken edge pixels adjacent to transparency
    img = cv.img
    px = img.load()
    edge = []
    for y in range(CELL_H):
        for x in range(CELL_W):
            if px[x, y][3] > 200:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if not (0 <= nx < CELL_W and 0 <= ny < CELL_H) or px[nx, ny][3] < 40:
                        edge.append((x, y)); break
    for (x, y) in edge:
        r, g, b, a = px[x, y]
        px[x, y] = (int(r * 0.74), int(g * 0.74), int(b * 0.74), a)
    return flip(img) if mirror else img

HORSE_COAT = [(112, 84, 58, 255), (76, 62, 50, 255), (142, 130, 114, 255)]
WOLF_COAT = [(88, 90, 94, 255), (62, 64, 70, 255), (106, 100, 92, 255)]

def draw_cavalry(faction, typ, variant, direction, pose):
    """Mounted sprite: horse (human) / giant wolf (orc), rider integral.
    typ 4 light (spear+shield / saber), typ 5 heavy (lance / maul-spear)."""
    mirror = direction in (5, 6, 7)
    d = {5: 3, 6: 2, 7: 1}.get(direction, direction)
    cloth, cloth_d, accent, shield_face = FACTIONS[faction]
    cloth = shade(cloth, VAR_SHADE[variant]); cloth_d = shade(cloth_d, VAR_SHADE[variant])
    orc = faction == 1
    heavy = typ == 5
    coat = (WOLF_COAT if orc else HORSE_COAT)[variant]
    coat_d = shade(coat, -30); coat_l = shade(coat, 26)
    skin = ORC_SKIN[variant] if orc else SKIN[variant]
    skin_d = ORC_SKIN_D[variant] if orc else shade(skin, -26)
    cv = Canvas()
    ground = 30
    profile = d == 2; front = d in (0, 1); back = d in (3, 4)

    if pose == 11:  # mount dead on its side, rider sprawled beside
        y = 24
        cv.poly([(3, y + 2), (17, y), (21, y + 3), (18, y + 6), (5, y + 6)], coat)
        cv.poly([(17, y), (22, y + 1), (22, y + 4), (18, y + 5)], coat_d)  # head
        if orc:
            cv.poly([(19, y - 1), (20, y - 3), (21, y - 1)], coat_d)  # ear
            cv.px(21, y + 3, BONE)
        else:
            cv.line(18, y - 1, 16, y + 2, coat_d, 2)  # mane
        for lx in (6, 9, 14, 16):  # stiff legs
            cv.line(lx, y + 5, lx - 2, y + 7, coat_d, 2)
        cv.line(3, y + 3, 0, y + 5, coat_d, 2)  # tail
        cv.rect(8, y - 2, 13, y + 1, cloth_d)   # saddle cloth
        # P0.6 rider sprawled flat on the ground beside the mount
        cv.rect(4, y + 6, 9, y + 7, cloth_d)    # legs
        cv.rect(9, y + 5, 15, y + 7, cloth)     # torso lying flat
        cv.rect(15, y + 6, 18, y + 7, skin)     # head on ground
        cv.line(11, y + 7, 8, y + 9, skin_d, 2)  # flung arm
        cv.rect(9, y - 1, 12, y - 1, (120, 44, 38, 255))
        return flip(cv.img) if mirror else cv.img

    # gait: (front leg dx,dy, back leg dx,dy) offsets, body bob
    gait = {0: (0, 0, 0, 0), 1: (2, -1, -2, 0), 2: (-2, 0, 2, -1),
            3: (6, -3, -6, -3), 4: (-3, -3, 3, -3)}.get(pose, (0, 0, 0, 0))  # P0.6 gallop stretch
    bob = -1 if pose in (3, 4) else 0
    fall = pose == 10
    body_y = 18 + bob + (3 if fall else 0)   # mount back line
    belly_y = body_y + 5

    def leg(x, dx, dy, c, w=2):
        knee_x = x + dx // 2
        cv.line(x, belly_y - 1, knee_x, (belly_y + ground) // 2 + dy // 2, c, w)
        cv.line(knee_x, (belly_y + ground) // 2 + dy // 2, x + dx, ground + dy, c, w)
        cv.px(x + dx, ground + dy, shade(c, -36))

    def rider(cx, seat_y, lean=0):
        # legs gripping mount
        cv.line(cx - 1, seat_y + 2, cx - 3, seat_y + 6, cloth_d, 2)
        cv.line(cx + 1, seat_y + 2, cx + 3, seat_y + 6, cloth_d, 2)
        cv.px(cx - 3, seat_y + 7, LEATHER_D); cv.px(cx + 3, seat_y + 7, LEATHER_D)
        ty = seat_y - 7 + (1 if orc else 0)
        half = 4 if orc else 3
        if heavy and orc: half += 1
        armor = IRON if orc else (STEEL if heavy else MAIL)
        armor_d = IRON_D if orc else STEEL_D
        cv.rect(cx - half, ty, cx + half, seat_y + 2, armor)
        cv.rect(cx - half, ty, cx - half + 1, seat_y + 2, armor_d)
        cv.rect(cx + half - 1, ty, cx + half, seat_y + 2, shade(armor, 22))
        if not orc:
            cv.rect(cx - 2, ty + 1, cx + 2, ty + 4, cloth)
            cv.px(cx, ty + 2, accent)
        else:
            cv.px(cx, ty + 2, BONE)
        cv.rect(cx - half, seat_y + 1, cx + half, seat_y + 2, LEATHER_D)
        hx = cx + lean
        hy = ty - 6
        if orc:
            cv.rect(hx - 3, hy + 2, hx + 3, hy + 5, skin)
            cv.rect(hx - 2, hy + 5, hx + 2, hy + 6, skin_d)
            if front:
                cv.px(hx - 2, hy + 4, (196, 120, 52, 255)); cv.px(hx + 2, hy + 4, (196, 120, 52, 255))
                cv.px(hx - 2, hy + 6, BONE); cv.px(hx + 2, hy + 6, BONE)
            cv.poly([(hx - 3, hy + 3), (hx + 3, hy + 3), (hx + 2, hy), (hx - 2, hy)], IRON)
            cv.poly([(hx - 3, hy + 2), (hx - 6, hy - 1), (hx - 3, hy)], BONE_D)
            cv.poly([(hx + 3, hy + 2), (hx + 6, hy - 1), (hx + 3, hy)], BONE_D)
            if heavy:
                for i in range(3):
                    cv.rect(hx - 1, hy - 1 - i, hx + 1, hy - 1 - i, (96, 34, 28, 255))
        else:
            cv.rect(hx - 2, hy + 2, hx + 2, hy + 6, skin)
            if front:
                cv.px(hx - 1, hy + 4, OUTLINE); cv.px(hx + 1, hy + 4, OUTLINE)
            cv.poly([(hx - 2, hy + 3), (hx + 2, hy + 3), (hx + 2, hy), (hx - 2, hy)], STEEL)
            cv.rect(hx - 2, hy, hx + 2, hy, STEEL_L)
            if heavy:  # plume
                for i in range(4):
                    cv.px(hx - 1 + i // 2, hy - 1 - i, accent)
                    cv.px(hx - i // 2, hy - 1 - i, shade(accent, -25))
        return ty

    def weapon(cx, ty, lean=0):
        # shield on left arm (not from behind)
        if not back:
            sx = cx - 5 if not profile else cx + 3
            sw = 2 if profile else 3
            if orc:
                cv.poly([(sx - sw, ty + 2), (sx + sw, ty + 2), (sx + sw - 1, ty + 8), (sx, ty + 10), (sx - sw + 1, ty + 8)], shield_face)
                cv.px(sx, ty + 1, BONE); cv.px(sx, ty + 5, IRON_L)
            else:
                cv.poly([(sx - sw, ty + 2), (sx + sw, ty + 2), (sx + sw, ty + 7), (sx, ty + 10), (sx - sw, ty + 7)], shield_face)
                cv.rect(sx, ty + 3, sx, ty + 8, accent)
                if not profile: cv.rect(sx - 2, ty + 5, sx + 2, ty + 5, accent)
        hx = cx + 4; hy = ty + 4
        cv.line(cx + 3, ty + 2, hx, hy, skin if orc else cloth, 3 if orc else 2)
        cv.px(hx, hy, skin)
        if heavy and not orc:  # couched lance
            if pose in (3, 4, 5, 6, 7) or profile:
                cv.line(hx - 6, hy + 2, hx + 8, hy - 2, WOOD, 2)
                cv.poly([(hx + 8, hy - 3), (hx + 11, hy - 2), (hx + 8, hy - 1)], BLADE_L)
                cv.px(hx + 3, hy, accent)
            else:
                cv.line(hx, hy + 6, hx + 2, hy - 8, WOOD, 2)
                cv.px(hx + 2, hy - 9, BLADE_L)
        elif heavy and orc:  # heavy spear / maul
            if pose in (3, 4, 5, 6, 7) or profile:
                cv.line(hx - 5, hy + 3, hx + 8, hy - 2, WOOD_D, 2)
                cv.poly([(hx + 8, hy - 4), (hx + 11, hy - 2), (hx + 8, hy)], IRON_L)
            else:
                cv.line(hx, hy + 6, hx + 2, hy - 10, WOOD_D, 2)
                cv.poly([(hx + 1, hy - 10), (hx + 4, hy - 10), (hx + 2, hy - 14)], IRON_L)
        elif orc:  # saber
            if pose == 6:
                cv.poly([(hx, hy), (hx + 5, hy - 3), (hx + 9, hy - 2), (hx + 5, hy + 1)], IRON_L)
            elif pose in (5, 7):
                cv.poly([(hx, hy), (hx + 3, hy - 6), (hx + 6, hy - 8), (hx + 3, hy - 3)], IRON_L)
            else:
                cv.poly([(hx, hy), (hx + 3, hy + 3), (hx + 2, hy + 6), (hx, hy + 3)], IRON_L)
        else:  # light spear
            if pose in (3, 4, 5, 6, 7):
                cv.line(hx - 5, hy + 2, hx + 8, hy - 2, WOOD)
                cv.line(hx + 8, hy - 2, hx + 11, hy - 2, BLADE)
            else:
                cv.line(hx, hy + 7, hx + 2, hy - 11, WOOD)
                cv.line(hx + 2, hy - 11, hx + 2, hy - 14, BLADE)

    if profile or d in (1, 3):
        shift = 0 if profile else (-2 if d == 1 else 2)
        bx0, bx1 = 3 + shift, 19 + shift  # body span, head to the right
        # far legs (darker), tail, body, near legs
        leg(bx1 - 3, gait[0], gait[1], coat_d)
        leg(bx0 + 2, gait[2], gait[3], coat_d)
        gallop = pose in (3, 4)
        if orc:  # bushy wolf tail, streaming flat at gallop
            tx = bx0 - 7 if gallop else bx0 - 4
            cv.poly([(bx0 + 1, body_y + 1), (tx, body_y - 1), (tx + 1, body_y + 4), (bx0 + 1, body_y + 4)], coat_d)
            cv.px(tx, body_y + 1, coat_l)
        else:
            cv.line(bx0 + 1, body_y, bx0 - (6 if gallop else 2), belly_y + (0 if gallop else 3), coat_d, 2)
            cv.line(bx0, body_y + 2, bx0 - (7 if gallop else 3), belly_y + (1 if gallop else 2), coat_d, 1)
        # body
        cv.poly([(bx0, body_y + 1), (bx0 + 3, body_y - 1), (bx1 - 3, body_y - 1),
                 (bx1, body_y + 2), (bx1 - 1, belly_y), (bx0 + 2, belly_y)], coat)
        cv.rect(bx0 + 2, belly_y - 1, bx1 - 2, belly_y, coat_d)
        cv.line(bx0 + 3, body_y, bx1 - 4, body_y, coat_l)
        if orc:  # shaggy hackles
            for i in range(6):
                cv.px(bx0 + 3 + i * 2, body_y - 2, coat_d)
        if heavy:  # barding: faction cloth / iron plates over flanks
            bard = IRON if orc else cloth
            cv.poly([(bx0 + 1, body_y + 2), (bx1 - 5, body_y + 2), (bx1 - 6, belly_y + 1),
                     (bx0 + 4, belly_y + 1)], bard)
            cv.line(bx0 + 3, belly_y + 1, bx1 - 6, belly_y + 1, accent if not orc else BONE_D)
            if orc:
                for i in range(4):
                    cv.px(bx0 + 4 + i * 3, body_y + 3, BONE_D)
        # neck + head
        nx, ny = bx1 - 2, body_y - 3
        if orc:  # wolf head: ears, snout, fangs
            cv.poly([(bx1 - 4, body_y + 1), (nx, ny), (nx + 3, ny + 1), (bx1, belly_y - 1)], coat)
            cv.poly([(nx, ny - 1), (nx + 5, ny), (nx + 6, ny + 2), (nx + 3, ny + 4), (nx, ny + 3)], coat)
            cv.poly([(nx + 1, ny - 1), (nx + 1, ny - 4), (nx + 3, ny - 1)], coat_d)
            cv.poly([(nx + 3, ny - 1), (nx + 4, ny - 4), (nx + 5, ny - 1)], coat_d)
            cv.px(nx + 5, ny + 2, OUTLINE)  # nose
            cv.px(nx + 3, ny + 1, (196, 120, 52, 255))  # amber eye
            cv.px(nx + 5, ny + 3, BONE); cv.px(nx + 4, ny + 3, BONE)  # fangs
            if pose in (3, 4, 6):
                cv.rect(nx + 4, ny + 3, nx + 6, ny + 4, (120, 44, 38, 255))  # open jaw
        else:  # horse head
            cv.poly([(bx1 - 4, body_y + 1), (nx + 1, ny - 2), (nx + 4, ny), (bx1, belly_y - 1)], coat)
            cv.poly([(nx + 1, ny - 2), (nx + 6, ny - 1), (nx + 6, ny + 2), (nx + 3, ny + 3)], coat)
            cv.poly([(nx + 1, ny - 2), (nx + 2, ny - 5), (nx + 3, ny - 2)], coat_d)  # ear
            cv.px(nx + 3, ny, OUTLINE)  # eye
            cv.px(nx + 6, ny + 1, coat_d)  # muzzle
            cv.line(nx, ny - 2, bx1 - 5, body_y, coat_d, 2)  # mane
            if heavy:
                cv.poly([(nx + 1, ny - 2), (nx + 5, ny - 1), (nx + 4, ny + 2), (nx + 2, ny + 1)], STEEL_D)  # chamfron
        leg(bx1 - 2, -gait[0], gait[1], coat)
        leg(bx0 + 3, -gait[2], gait[3], coat)
        # saddle + rider
        cx = (bx0 + bx1) // 2 - 1
        cv.rect(cx - 4, body_y - 2, cx + 4, body_y + 1, cloth_d if not orc else HIDE_D)
        lean = 2 if pose in (3, 4, 6) else (-2 if pose == 9 else 0)
        ty = rider(cx + (2 if fall else 0), body_y - 1, lean)
        weapon(cx + (2 if fall else 0), ty, lean)
    elif front:
        cx = 12
        leg(cx - 4, gait[0], gait[1], coat_d); leg(cx + 4, -gait[0], gait[1], coat_d)
        cv.poly([(cx - 6, body_y + 1), (cx + 6, body_y + 1), (cx + 5, belly_y + 1), (cx - 5, belly_y + 1)], coat)
        if heavy:
            cv.poly([(cx - 6, body_y + 2), (cx + 6, body_y + 2), (cx + 5, belly_y + 2), (cx - 5, belly_y + 2)],
                    IRON if orc else cloth)
        leg(cx - 3, -gait[0], 0, coat); leg(cx + 3, gait[0], 0, coat)
        # head facing camera, below rider
        hy = body_y - 4
        if orc:
            cv.poly([(cx - 4, hy), (cx + 4, hy), (cx + 3, hy + 6), (cx, hy + 8), (cx - 3, hy + 6)], coat)
            cv.poly([(cx - 4, hy), (cx - 4, hy - 4), (cx - 1, hy - 1)], coat_d)
            cv.poly([(cx + 4, hy), (cx + 4, hy - 4), (cx + 1, hy - 1)], coat_d)
            cv.px(cx - 2, hy + 2, (196, 120, 52, 255)); cv.px(cx + 2, hy + 2, (196, 120, 52, 255))
            cv.rect(cx - 1, hy + 6, cx + 1, hy + 7, coat_d)
            cv.px(cx - 2, hy + 6, BONE); cv.px(cx + 2, hy + 6, BONE)
        else:
            cv.poly([(cx - 3, hy), (cx + 3, hy), (cx + 2, hy + 7), (cx - 2, hy + 7)], coat)
            cv.poly([(cx - 3, hy), (cx - 2, hy - 4), (cx - 1, hy)], coat_d)
            cv.poly([(cx + 3, hy), (cx + 2, hy - 4), (cx + 1, hy)], coat_d)
            cv.px(cx - 2, hy + 2, OUTLINE); cv.px(cx + 2, hy + 2, OUTLINE)
            cv.rect(cx - 2, hy + 6, cx + 2, hy + 7, coat_d)
            cv.line(cx, hy - 2, cx, hy + 3, coat_d, 2)  # forelock
        ty = rider(cx, body_y - 1, 0)
        weapon(cx, ty)
    else:  # back: rump + tail, rider back
        cx = 12
        leg(cx - 4, gait[2], gait[3], coat_d); leg(cx + 4, -gait[2], gait[3], coat_d)
        cv.poly([(cx - 6, body_y), (cx + 6, body_y), (cx + 5, belly_y + 1), (cx - 5, belly_y + 1)], coat)
        cv.line(cx - 5, body_y + 1, cx - 3, belly_y, coat_l)
        if heavy:
            cv.poly([(cx - 6, body_y + 2), (cx + 6, body_y + 2), (cx + 5, belly_y + 2), (cx - 5, belly_y + 2)],
                    IRON if orc else cloth)
        if orc:
            cv.poly([(cx - 2, body_y), (cx + 2, body_y), (cx + 1, belly_y + 4), (cx - 1, belly_y + 4)], coat_d)
        else:
            cv.line(cx, body_y, cx - 1, belly_y + 4, coat_d, 2)
        leg(cx - 3, -gait[2], 0, coat); leg(cx + 3, gait[2], 0, coat)
        ty = rider(cx, body_y - 1, 0)
        weapon(cx, ty)

    img = cv.img
    px = img.load()
    edge = []
    for y in range(CELL_H):
        for x in range(CELL_W):
            if px[x, y][3] > 200:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if not (0 <= nx < CELL_W and 0 <= ny < CELL_H) or px[nx, ny][3] < 40:
                        edge.append((x, y)); break
    for (x, y) in edge:
        r, g, b, a = px[x, y]
        px[x, y] = (int(r * 0.74), int(g * 0.74), int(b * 0.74), a)
    return flip(img) if mirror else img


def flip(img):
    return img.transpose(Image.FLIP_LEFT_RIGHT)

def main():
    total = 2 * 6 * 3 * 8 * 12
    rows = (total + COLS - 1) // COLS
    atlas = Image.new("RGBA", (COLS * CELL_W, rows * CELL_H), (0, 0, 0, 0))
    for faction in range(2):
        for typ in range(6):
            for variant in range(3):
                for direction in range(8):
                    for pose in range(12):
                        idx = ((((faction * 6 + typ) * 3 + variant) * 8 + direction) * 12 + pose)
                        spr = draw_soldier(faction, typ, variant, direction, pose)
                        # Fill transparent RGB with faction cloth (alpha stays 0):
                        # mipmap averaging then pulls distant soldiers toward their
                        # faction colour instead of transparent black.
                        cloth = FACTIONS[faction][0]
                        px = spr.load()
                        for yy in range(CELL_H):
                            for xx in range(CELL_W):
                                if px[xx, yy][3] == 0:
                                    px[xx, yy] = (cloth[0], cloth[1], cloth[2], 0)
                        atlas.paste(spr, ((idx % COLS) * CELL_W, (idx // COLS) * CELL_H))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    atlas.save(OUT)
    print(f"atlas {atlas.size} frames={total} -> {OUT}")
    # contact sheet for visual check: all types/variants/poses, dir 0,2,4, both factions
    sheet = Image.new("RGBA", (12 * CELL_W * 2, 36 * CELL_H * 2), (54, 52, 46, 255))
    r = 0
    for faction in range(2):
        for typ in range(6):
            for direction in (0, 2, 4):
                for pose in range(12):
                    spr = draw_soldier(faction, typ, pose % 3, direction, pose)
                    big = spr.resize((CELL_W * 2, CELL_H * 2), Image.NEAREST)
                    sheet.paste(big, (pose * CELL_W * 2, r * CELL_H * 2), big)
                r += 1
    sheet.save("/tmp/atlas_contact.png")
    print("contact sheet /tmp/atlas_contact.png", sheet.size)

if __name__ == "__main__":
    main()
