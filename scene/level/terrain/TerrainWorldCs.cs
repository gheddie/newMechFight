using Godot;

[GlobalClass]
public partial class TerrainWorldCs : RefCounted
{
	public float GetEdgeFactor(float x, float z, float flatSpawnRadius)
	{
		float distFromCenter = new Vector2(x, z).Length();
		float edgeFactor = Mathf.Clamp((distFromCenter - flatSpawnRadius) / 14.0f, 0.0f, 1.0f);
		return Mathf.SmoothStep(0.0f, 1.0f, edgeFactor);
	}

	public float GetHeightAt(
		float x,
		float z,
		FastNoiseLite noise,
		FastNoiseLite detailNoise,
		float hillHeight,
		float detailHeight,
		float flatSpawnRadius)
	{
		float edgeFactor = GetEdgeFactor(x, z, flatSpawnRadius);
		float n = (noise.GetNoise2D(x, z) + 1.0f) * 0.5f;
		float detail = detailNoise.GetNoise2D(x, z) * detailHeight;
		return (n * hillHeight + detail) * edgeFactor;
	}

	public ArrayMesh GenerateTerrainMesh(
		float terrainSize,
		int subdivisions,
		FastNoiseLite noise,
		FastNoiseLite detailNoise,
		float hillHeight,
		float detailHeight,
		float flatSpawnRadius,
		Material terrainMaterial)
	{
		PlaneMesh plane = new PlaneMesh
		{
			Size = new Vector2(terrainSize, terrainSize),
			SubdivideWidth = subdivisions,
			SubdivideDepth = subdivisions,
		};

		SurfaceTool st = new SurfaceTool();
		st.CreateFrom(plane, 0);
		Godot.Collections.Array meshData = st.CommitToArrays();

		Vector3[] vertices = meshData[(int)Mesh.ArrayType.Vertex].AsVector3Array();
		Color[] colors = new Color[vertices.Length];

		Color colValley = new Color(0.24f, 0.28f, 0.22f);
		Color colMid = new Color(0.35f, 0.36f, 0.30f);
		Color colRidge = new Color(0.46f, 0.44f, 0.40f);
		Color colGravel = new Color(0.41f, 0.39f, 0.36f);
		float safeHill = Mathf.Max(hillHeight, 0.01f);

		for (int i = 0; i < vertices.Length; i++)
		{
			Vector3 v = vertices[i];
			float h = GetHeightAt(v.X, v.Z, noise, detailNoise, hillHeight, detailHeight, flatSpawnRadius);
			v.Y = h;
			vertices[i] = v;

			float heightRatio = Mathf.Clamp(h / safeHill, 0.0f, 1.0f);
			Color baseCol = heightRatio < 0.5f
				? colValley.Lerp(colMid, heightRatio * 2.0f)
				: colMid.Lerp(colRidge, (heightRatio - 0.5f) * 2.0f);

			float gravelPatch = Mathf.Clamp((detailNoise.GetNoise2D(v.X * 1.4f, v.Z * 1.4f) + 0.2f) * 1.1f, 0.0f, 1.0f);
			colors[i] = baseCol.Lerp(colGravel, gravelPatch * 0.55f);
		}

		meshData[(int)Mesh.ArrayType.Vertex] = vertices;
		meshData[(int)Mesh.ArrayType.Color] = colors;

		ArrayMesh arrayMesh = new ArrayMesh();
		arrayMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, meshData);

		SurfaceTool finalSt = new SurfaceTool();
		finalSt.CreateFrom(arrayMesh, 0);
		finalSt.GenerateNormals();
		finalSt.GenerateTangents();
		ArrayMesh finalMesh = finalSt.Commit();
		finalMesh.SurfaceSetMaterial(0, terrainMaterial);
		return finalMesh;
	}

	public ArrayMesh CreateProceduralRockMesh(int rockSeed, int radialSegs = 10, int ringCount = 6)
	{
		SphereMesh sphere = new SphereMesh
		{
			Radius = 1.0f,
			Height = 1.6f,
			RadialSegments = radialSegs,
			Rings = ringCount,
		};

		SurfaceTool st = new SurfaceTool();
		st.CreateFrom(sphere, 0);
		Godot.Collections.Array arrays = st.CommitToArrays();
		Vector3[] verts = arrays[(int)Mesh.ArrayType.Vertex].AsVector3Array();

		FastNoiseLite rockNoise = new FastNoiseLite
		{
			Seed = rockSeed,
			Frequency = 1.4f,
		};

		for (int i = 0; i < verts.Length; i++)
		{
			Vector3 v = verts[i];
			float n = rockNoise.GetNoise3Dv(v * 1.8f);
			v *= 0.85f + n * 0.35f;
			if (v.Y < 0.0f)
			{
				v.Y *= 0.55f;
			}
			verts[i] = v;
		}

		arrays[(int)Mesh.ArrayType.Vertex] = verts;
		ArrayMesh rawMesh = new ArrayMesh();
		rawMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);

		SurfaceTool flatSt = new SurfaceTool();
		flatSt.CreateFrom(rawMesh, 0);
		flatSt.Deindex();
		flatSt.GenerateNormals();
		return flatSt.Commit();
	}

	public MultiMesh BuildScreeMultiMesh(
		int screeCount,
		int noiseSeed,
		float terrainSize,
		float screeClearRadius,
		float screeRockClusterChance,
		float minScreeScale,
		float maxScreeScale,
		Godot.Collections.Array<Godot.Collections.Dictionary> rockCenters,
		FastNoiseLite noise,
		FastNoiseLite detailNoise,
		float hillHeight,
		float detailHeight,
		float flatSpawnRadius)
	{
		RandomNumberGenerator rng = new RandomNumberGenerator
		{
			Seed = (ulong)(noiseSeed + 303),
		};

		ArrayMesh screeMesh = CreateProceduralRockMesh(noiseSeed + 509, 6, 4);
		MultiMesh multimesh = new MultiMesh
		{
			TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
			UseColors = true,
			Mesh = screeMesh,
			InstanceCount = screeCount,
		};

		Color[] palette =
		{
			new Color(0.33f, 0.32f, 0.30f),
			new Color(0.41f, 0.39f, 0.36f),
			new Color(0.47f, 0.44f, 0.40f),
			new Color(0.29f, 0.29f, 0.27f),
		};

		float halfLimit = (terrainSize * 0.5f) - 3.0f;
		int placed = 0;
		int attempts = 0;

		while (placed < screeCount && attempts < screeCount * 8)
		{
			attempts++;
			float sx;
			float sz;

			if (rockCenters.Count > 0 && rng.Randf() < screeRockClusterChance)
			{
				Godot.Collections.Dictionary rockInfo = rockCenters[rng.RandiRange(0, rockCenters.Count - 1)];
				Vector2 center = rockInfo["pos"].AsVector2();
				float rockR = rockInfo["radius"].AsSingle();
				float angle = rng.RandfRange(0.0f, Mathf.Tau);
				float dist = rockR + rng.RandfRange(0.35f, 4.8f);
				sx = Mathf.Clamp(center.X + Mathf.Cos(angle) * dist, -halfLimit, halfLimit);
				sz = Mathf.Clamp(center.Y + Mathf.Sin(angle) * dist, -halfLimit, halfLimit);
			}
			else
			{
				sx = rng.RandfRange(-halfLimit, halfLimit);
				sz = rng.RandfRange(-halfLimit, halfLimit);
			}

			if (new Vector2(sx, sz).Length() < screeClearRadius)
			{
				continue;
			}

			float sy = GetHeightAt(sx, sz, noise, detailNoise, hillHeight, detailHeight, flatSpawnRadius);
			float baseS = rng.RandfRange(minScreeScale, maxScreeScale);
			Vector3 pieceScale = new Vector3(
				baseS * rng.RandfRange(0.75f, 1.45f),
				baseS * rng.RandfRange(0.45f, 0.95f),
				baseS * rng.RandfRange(0.75f, 1.45f));

			Basis basis = Basis.FromEuler(new Vector3(
				rng.RandfRange(-0.4f, 0.4f),
				rng.RandfRange(0.0f, Mathf.Tau),
				rng.RandfRange(-0.4f, 0.4f))).Scaled(pieceScale);

			Transform3D xform = new Transform3D(basis, new Vector3(sx, sy - 0.18f * pieceScale.Y, sz));
			multimesh.SetInstanceTransform(placed, xform);
			multimesh.SetInstanceColor(placed, palette[rng.RandiRange(0, palette.Length - 1)]);
			placed++;
		}

		multimesh.VisibleInstanceCount = placed;
		return multimesh;
	}
}
