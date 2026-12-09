using System;
using System.Collections.Generic;
using System.Text;
using System.Globalization;

public static class FernGen {
	static Random rng = new Random(11);
	static double Rnd(double a, double b) { return a + (b - a) * rng.NextDouble(); }
	static double Cl(double v) { return Math.Max(8, Math.Min(2040, v)); }
	static string I(double v) { return ((int)Math.Round(v)).ToString(CultureInfo.InvariantCulture); }
	static string F(double v) { return Math.Round(v, 2).ToString(CultureInfo.InvariantCulture); }

	static List<string> polys = new List<string>();
	static List<string> props = new List<string>();
	static int seed = 100;
	static List<double[]> trail, ringLine, r1, r2;

	static string PtsJson(List<double[]> pts) {
		var sb = new StringBuilder("[");
		for (int i = 0; i < pts.Count; i++) { if (i > 0) sb.Append(","); sb.Append("[" + I(Cl(pts[i][0])) + "," + I(Cl(pts[i][1])) + "]"); }
		return sb.Append("]").ToString();
	}
	static void Poly(string type, List<double[]> pts, int level, string extra) {
		string s = "{\"type\":\"" + type + "\"" + (level != 1 ? ",\"level\":" + level : "") + (extra ?? "") + ",\"points\":" + PtsJson(pts) + "}";
		polys.Add(s);
	}
	static List<double[]> Ellipse(double cx, double cy, double rx, double ry, int n, double jit) {
		var l = new List<double[]>();
		for (int i = 0; i < n; i++) { double a = 2 * Math.PI * i / n; double j = 1 + Rnd(-jit, jit); l.Add(new[] { cx + rx * j * Math.Cos(a), cy + ry * j * Math.Sin(a) }); }
		return l;
	}
	static List<double[]> Smooth(double[][] c, int sub) {
		var o = new List<double[]>();
		int n = c.Length;
		for (int i = 0; i < n - 1; i++) {
			var p0 = c[Math.Max(0, i - 1)]; var p1 = c[i]; var p2 = c[i + 1]; var p3 = c[Math.Min(n - 1, i + 2)];
			for (int k = 0; k < sub; k++) {
				double t = (double)k / sub, t2 = t * t, t3 = t2 * t;
				var p = new double[2];
				for (int d = 0; d < 2; d++)
					p[d] = 0.5 * (2 * p1[d] + (-p0[d] + p2[d]) * t + (2 * p0[d] - 5 * p1[d] + 4 * p2[d] - p3[d]) * t2 + (-p0[d] + 3 * p1[d] - 3 * p2[d] + p3[d]) * t3);
				o.Add(p);
			}
		}
		o.Add(new[] { c[n - 1][0], c[n - 1][1] });
		return o;
	}
	static List<double[]> Band(List<double[]> line, double hw) {
		var L = new List<double[]>(); var R = new List<double[]>();
		for (int i = 0; i < line.Count; i++) {
			int i0 = Math.Max(0, i - 1), i1 = Math.Min(line.Count - 1, i + 1);
			double dx = line[i1][0] - line[i0][0], dy = line[i1][1] - line[i0][1];
			double l = Math.Sqrt(dx * dx + dy * dy); double nx = -dy / l, ny = dx / l;
			L.Add(new[] { line[i][0] + nx * hw, line[i][1] + ny * hw });
			R.Add(new[] { line[i][0] - nx * hw, line[i][1] - ny * hw });
		}
		R.Reverse(); L.AddRange(R); return L;
	}
	static double DistLine(double px, double py, List<double[]> line) {
		double m = 1e9;
		for (int i = 0; i < line.Count - 1; i++) {
			double ax = line[i][0], ay = line[i][1], dx = line[i + 1][0] - ax, dy = line[i + 1][1] - ay;
			double l = dx * dx + dy * dy, t = l > 0 ? Math.Max(0, Math.Min(1, ((px - ax) * dx + (py - ay) * dy) / l)) : 0;
			double cx = ax + t * dx - px, cy = ay + t * dy - py;
			m = Math.Min(m, Math.Sqrt(cx * cx + cy * cy));
		}
		return m;
	}
	static void Prop(string type, double x, double y, double sc, int level, string loot, string extra) {
		seed++;
		string s = "{\"type\":\"" + type + "\",\"pos\":[" + I(x) + "," + I(y) + "],\"scale\":" + F(sc) + ",\"rot\":" + F(Rnd(0, 6.28)) + ",\"seed\":" + seed
			+ (level != 1 ? ",\"level\":" + level : "") + (loot != null ? ",\"loot\":\"" + loot + "\"" : "") + (extra ?? "") + "}";
		props.Add(s);
	}
	static bool InHill(double x, double y) { double a = (x - 700) / 430, b = (y - 1560) / 375; return a * a + b * b < 1; }
	static bool InPlateau(double x, double y) { return x > 1230 && y < 470; }
	static List<string> walls = new List<string>();
	static void Cliff(List<double[]> pts, bool flip) {
		walls.Add("{\"points\":" + PtsJson(pts) + ",\"closed\":false,\"width\":28,\"style\":\"cliff\"" + (flip ? ",\"flip\":true" : "") + "}");
	}
	static double YOn(List<double[]> line, double x) {
		double best = 1e9, y = 0;
		foreach (var p in line) { double d = Math.Abs(p[0] - x); if (d < best) { best = d; y = p[1]; } }
		return y;
	}
	static void Cluster(double cx, double cy, double rad, int trees, int bushes) {
		int placed = 0, tries = 0;
		while (placed < trees + bushes && tries < 800) {
			tries++;
			double a = Rnd(0, 6.28), r = rad * Math.Sqrt(rng.NextDouble());
			double x = cx + r * Math.Cos(a), y = cy + r * Math.Sin(a);
			if (x < 30 || x > 2018 || y < 30 || y > 2018) continue;
			if (DistLine(x, y, trail) < 110) continue;
			if (DistLine(x, y, ringLine) < 90) continue;
			if (DistLine(x, y, r1) < 70 || DistLine(x, y, r2) < 70) continue;
			if (InHill(x, y) || InPlateau(x, y)) continue;
			bool tree = placed < trees;
			Prop(tree ? "tree" : "bush", x, y, tree ? Rnd(0.9, 1.3) : Rnd(0.8, 1.2), 1, null, null);
			placed++;
		}
	}

	public static string Build() {
		// darker undergrowth
		double[][] dark = {
			new double[]{150,150,260,200}, new double[]{560,200,230,150}, new double[]{120,1050,150,260}, new double[]{100,1600,220,300}, new double[]{150,1950,260,120},
			new double[]{1920,620,160,200}, new double[]{1940,1000,150,240}, new double[]{1930,1400,150,240}, new double[]{1900,1820,200,220}, new double[]{1000,1960,260,100},
			new double[]{1000,1010,170,120}, new double[]{1500,640,160,110}, new double[]{700,520,150,100} };
		foreach (var d in dark) Poly("grass_dark", Ellipse(d[0], d[1], d[2], d[3], 14, 0.18), 1, null);

		// main winding trail
		trail = Smooth(new[] {
			new double[]{0,900}, new double[]{260,830}, new double[]{560,770}, new double[]{860,740}, new double[]{1160,780}, new double[]{1400,880},
			new double[]{1500,1060}, new double[]{1440,1260}, new double[]{1380,1440}, new double[]{1360,1620}, new double[]{1460,1800}, new double[]{1580,1930}, new double[]{1620,2048} }, 5);
		Poly("dirt", Band(trail, 56), 1, null);
		Poly("dirt", Ellipse(60, 900, 110, 150, 12, 0.05), 1, null);
		Poly("dirt", Ellipse(1470, 1000, 110, 90, 12, 0.08), 1, null);
		Poly("dirt", Ellipse(1380, 1520, 100, 110, 12, 0.08), 1, null);
		Poly("dirt", Ellipse(1610, 2000, 120, 60, 12, 0.05), 1, null);
		// side loop heading back left toward the hill gap
		var branch = Smooth(new[] { new double[]{1440,1260}, new double[]{1260,1330}, new double[]{1080,1250}, new double[]{860,1150}, new double[]{720,1170} }, 4);
		Poly("dirt", Band(branch, 40), 1, null);

		// sandy patch
		Poly("sand", Ellipse(1130, 650, 68, 42, 12, 0.06), 1, null);

		// rock ridges
		r1 = Smooth(new[] { new double[]{430,0}, new double[]{330,170}, new double[]{190,330}, new double[]{60,480}, new double[]{0,590} }, 4);
		Poly("stone_rough", Band(r1, 46), 1, null);
		r2 = Smooth(new[] { new double[]{1050,0}, new double[]{1130,250}, new double[]{1400,440}, new double[]{1760,480}, new double[]{1960,350}, new double[]{2048,240} }, 4);
		Poly("stone_rough", Band(r2, 46), 1, null);
		double cx = 700, cy = 1560;
		var ring = new List<double[]>(); ringLine = new List<double[]>();
		for (int d = -65; d <= 245; d += 10) { double a = d * Math.PI / 180; ring.Add(new[] { cx + 460 * Math.Cos(a), cy + 400 * Math.Sin(a) }); ringLine.Add(new[] { cx + 415 * Math.Cos(a), cy + 360 * Math.Sin(a) }); }
		for (int d = 245; d >= -65; d -= 10) { double a = d * Math.PI / 180; ring.Add(new[] { cx + 370 * Math.Cos(a), cy + 320 * Math.Sin(a) }); }
		Poly("stone_rough", ring, 1, null);

		// cliff edges (block walking, not shots): ring with a stair gap at the top, the two northern ridges
		var ringCliff = new List<double[]>();
		for (int d = -82; d <= 262; d += 8) { double a = d * Math.PI / 180; ringCliff.Add(new[] { cx + 415 * Math.Cos(a), cy + 360 * Math.Sin(a) }); }
		Cliff(ringCliff, true);
		Cliff(r1, true);
		var r2a = new List<double[]>(); var r2b = new List<double[]>();
		foreach (var p in r2) { if (p[0] < 1665) r2a.Add(p); else if (p[0] > 1735) r2b.Add(p); }
		Cliff(r2a, false); Cliff(r2b, false);
		double stY = YOn(r2, 1700);

		// raised plateaus on level 2
		Poly("grass", Ellipse(700, 1560, 405, 352, 24, 0.0), 2, null);
		Poly("grass_dark", Ellipse(640, 1610, 90, 60, 10, 0.1), 2, null);
		var plat = new List<double[]> { new double[]{1240,8} };
		foreach (var p in r2) if (p[0] >= 1240) plat.Add(new[] { p[0], p[1] - 4 });
		plat.Add(new double[]{2040,8});
		Poly("grass", plat, 2, null);
		Poly("grass_dark", Ellipse(1650, 180, 150, 70, 12, 0.1), 2, null);

		// destination at the bottom-right trail exit
		Poly("destination", new List<double[]> { new double[]{1530,1985}, new double[]{1720,1985}, new double[]{1720,2044}, new double[]{1530,2044} }, 1, ",\"bounties\":true");

		// foliage clusters
		Cluster(130, 130, 150, 5, 3); Cluster(560, 230, 140, 4, 3); Cluster(300, 470, 110, 3, 2);
		Cluster(80, 1150, 130, 3, 2); Cluster(70, 1520, 160, 5, 3); Cluster(80, 1900, 150, 4, 3);
		Cluster(1900, 650, 150, 5, 3); Cluster(1950, 1000, 150, 5, 3); Cluster(1900, 1400, 150, 5, 3); Cluster(1900, 1830, 150, 4, 3);
		Cluster(1000, 1010, 120, 2, 2); Cluster(700, 520, 100, 2, 3); Cluster(1520, 640, 100, 2, 2);
		Cluster(1020, 1940, 140, 3, 2); Cluster(1720, 1100, 110, 2, 3); Cluster(1240, 1530, 80, 1, 2);

		// boulders along the ridges (skip ring top-gap stairs area and the trail)
		string[] bk = { "boulder_tan", "rock", "boulder_tan_cluster", "rock", "boulder_tan_slab" };
		int ri = 0;
		foreach (var ln in new[] { r1, r2, ringLine }) {
			for (int i = 0; i < ln.Count; i += 2) {
				double x = ln[i][0] + Rnd(-20, 20), y = ln[i][1] + Rnd(-20, 20);
				if (x < 24 || x > 2024 || y < 24 || y > 2024) continue;
				if (DistLine(x, y, trail) < 90) continue;
				if (Math.Abs(x - 700) < 110 && Math.Abs(y - 1200) < 110) continue;   // hill stairs approach
				if (Math.Abs(x - 1700) < 110 && Math.Abs(y - stY) < 110) continue;   // plateau stairs approach
				Prop(bk[ri % bk.Length], x, y, Rnd(0.9, 1.2), 1, null, null);
				ri++;
			}
		}
		// rocks by the trail
		Prop("rock", 1024, 1120, 1.0, 1, null, null);
		Prop("rock", 1880, 1500, 0.9, 1, null, null);
		Prop("boulder_tan_cluster", 760, 640, 1.0, 1, null, null);
		Prop("rock", 1290, 1190, 0.8, 1, null, null);
		// supplies
		Prop("crate", 1060, 880, 1.0, 1, "food", null);
		Prop("barrel", 1530, 1330, 1.0, 1, "water", null);
		Prop("weapon", 300, 960, 1.0, 1, "shotgun", null);
		// hill top (level 2)
		Prop("bush", 610, 1500, 1.0, 2, null, null); Prop("bush", 800, 1570, 1.0, 2, null, null);
		Prop("bush", 680, 1670, 1.1, 2, null, null); Prop("bush", 540, 1600, 0.9, 2, null, null);
		Prop("crate", 760, 1470, 1.0, 2, "potion", null);
		Prop("xp", 700, 1580, 1.0, 2, null, ",\"xp\":40");
		// north plateau (level 2)
		Prop("tree", 1450, 130, 1.2, 2, null, null); Prop("tree", 1900, 150, 1.1, 2, null, null);
		Prop("bush", 1580, 240, 1.0, 2, null, null); Prop("bush", 1820, 250, 1.0, 2, null, null); Prop("bush", 1380, 100, 1.0, 2, null, null);
		Prop("barrel", 1700, 120, 1.0, 2, "gold", null);
		Prop("crate", 1520, 90, 1.0, 2, "food", null);
		Prop("xp", 1760, 200, 1.0, 2, null, ",\"xp\":50");

		// hill: climbs south from the ring gap (rot pi = up toward +y); plateau: climbs north over the ridge (rot 0)
		string stairs = "[{\"pos\":[700,1210],\"rot\":3.14,\"level\":1,\"to\":2,\"width\":56,\"depth\":96},{\"pos\":[1700," + I(stY) + "],\"rot\":0,\"level\":1,\"to\":2,\"width\":56,\"depth\":96}]";

		string npcs = "["
			+ "{\"name\":\"Trail Bandit\",\"pos\":[900,690],\"weapon\":\"pistol\",\"loot\":\"gold\",\"disposition\":\"hostile\",\"patrol\":[],\"head\":1,\"guard\":true,\"guard_dir\":180},"
			+ "{\"name\":\"Ridge Lookout\",\"pos\":[1560,260],\"level\":2,\"weapon\":\"pistol\",\"loot\":\"food\",\"disposition\":\"hostile\",\"patrol\":[],\"head\":2,\"guard\":true,\"guard_dir\":90},"
			+ "{\"name\":\"Bend Raider\",\"pos\":[1580,1120],\"weapon\":\"shotgun\",\"loot\":\"gold\",\"disposition\":\"hostile\",\"patrol\":[],\"head\":3,\"guard\":true,\"guard_dir\":90},"
			+ "{\"name\":\"Hill Scout\",\"pos\":[1150,1250],\"weapon\":\"pistol\",\"loot\":\"potion\",\"disposition\":\"hostile\",\"patrol\":[[1090,1190],[1210,1190],[1210,1310],[1090,1310]],\"head\":4},"
			+ "{\"name\":\"Road Guard\",\"pos\":[1250,1720],\"weapon\":\"shotgun\",\"loot\":\"gold\",\"disposition\":\"hostile\",\"patrol\":[[1190,1660],[1310,1660],[1310,1780],[1190,1780]],\"head\":0},"
			+ "{\"name\":\"Dutch Harlan\",\"pos\":[1500,1800],\"weapon\":\"shotgun\",\"loot\":\"gold\",\"disposition\":\"hostile\",\"patrol\":[],\"head\":5,\"hp\":55,\"xp\":40,\"bounty\":true,\"guard\":true,\"guard_dir\":200}"
			+ "]";

		Func<string, int, int, string, int, int, int, int, int, int, double, string, string> An =
			(sp, x, y, disp, hp, xp, act, spd, dmin, dmax, aggro, col) =>
				"{\"species\":\"" + sp + "\",\"pos\":[" + x + "," + y + "],\"disposition\":\"" + disp + "\",\"hp\":" + hp + ",\"xp\":" + xp + ",\"actions\":" + act + ",\"speed\":" + spd
				+ ",\"dmg_min\":" + dmin + ",\"dmg_max\":" + dmax + ",\"aggro\":" + F(aggro) + (col != null ? ",\"color\":\"" + col + "\"" : "")
				+ ",\"facing\":0,\"stay\":false,\"saddle\":false,\"scale\":1.0,\"patrol\":[]}";
		string animals = "[" + string.Join(",", new[] {
			An("boar", 470, 620, "hostile", 45, 22, 1, 5, 6, 12, 5.0, null),
			An("boar", 1780, 1250, "hostile", 45, 22, 1, 5, 6, 12, 5.0, null),
			An("snake", 1180, 1060, "hostile", 8, 4, 1, 3, 4, 8, 2.0, "green"),
			An("snake", 420, 1260, "hostile", 8, 4, 1, 3, 4, 8, 2.0, "brown"),
			An("snake", 1080, 1890, "hostile", 8, 4, 1, 3, 4, 8, 2.0, "orange"),
			An("deer", 250, 1700, "flee", 25, 12, 1, 6, 3, 7, 4.0, null),
			An("deer", 1650, 220, "flee", 25, 12, 1, 6, 3, 7, 4.0, null) }) + "]";
		// the plateau deer is level 2: patch it in
		animals = animals.Replace("\"pos\":[1650,220],", "\"pos\":[1650,220],\"level\":2,");

		var sb = new StringBuilder();
		sb.Append("{\n\t\"version\": 2,\n\t\"theme\": \"fantasy\",\n\t\"size\": [2048, 2048],\n\t\"ambient\": \"9ea3b8\",\n\t\"background\": \"grass\",\n\t\"spawn\": [90, 880],\n");
		sb.Append("\t\"polygons\": [\n\t\t" + string.Join(",\n\t\t", polys) + "\n\t],\n");
		sb.Append("\t\"walls\": [\n\t\t" + string.Join(",\n\t\t", walls) + "\n\t],\n");
		sb.Append("\t\"props\": [\n\t\t" + string.Join(",\n\t\t", props) + "\n\t],\n");
		sb.Append("\t\"lights\": [],\n");
		sb.Append("\t\"npcs\": " + npcs + ",\n");
		sb.Append("\t\"animals\": " + animals + ",\n");
		sb.Append("\t\"openings\": [],\n\t\"roofs\": [],\n");
		sb.Append("\t\"stairs\": " + stairs + "\n}\n");
		return sb.ToString();
	}
}
