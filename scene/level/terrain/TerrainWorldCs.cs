using System.Collections.Generic;
using Godot;

[Tool]
[GlobalClass]
public partial class TerrainWorldCs : BaseLevelCs
{
	[ExportGroup("Landschafts-Größe")]
	[Export] public float TerrainSize { get; set; } = 160.0f;
	[Export] public int Subdivisions { get; set; } = 160;

	[ExportGroup("Hügel & Wellen")]
	[Export] public float HillHeight { get; set; } = 4.5f;
	[Export] public float NoiseFrequency { get; set; } = 0.018f;
	[Export] public float DetailHeight { get; set; } = 0.35f;
	[Export] public float DetailFrequency { get; set; } = 0.14f;
	[Export] public float FlatSpawnRadius { get; set; } = 10.0f;
	[Export] public int NoiseSeed { get; set; } = 42;

	[ExportGroup("Felsen & Deckung")]
	[Export] public int RockCount { get; set; } = 35;
	[Export] public float MinRockScale { get; set; } = 0.8f;
	[Export] public float MaxRockScale { get; set; } = 3.2f;
	[Export] public float RockClearRadius { get; set; } = 14.0f;

	[ExportGroup("Loses Geröll")]
	[Export] public int ScreeCount { get; set; } = 420;
	[Export] public float MinScreeScale { get; set; } = 0.08f;
	[Export] public float MaxScreeScale { get; set; } = 0.34f;
	[Export] public float ScreeClearRadius { get; set; } = 6.5f;
	[Export] public float ScreeRockClusterChance { get; set; } = 0.55f;

	private MeshInstance3D _terrainMeshInstance;
	private CollisionShape3D _terrainCollision;
	private Node3D _rocksContainer;
	private CharacterBody3D _robot;
	private CharacterBody3D _targetJeep;

	private FastNoiseLite _noise;
	private FastNoiseLite _detailNoise;
	private readonly List<(Vector2 Pos, float Radius)> _rockCenters = new List<(Vector2, float)>();
	private Mesh _cachedTerrainMesh;
	private Shape3D _cachedTerrainShape;

	public override void _Ready()
	{
		base._Ready();

		_terrainMeshInstance = GetNode<MeshInstance3D>("TerrainMesh");
		_terrainCollision = GetNode<CollisionShape3D>("TerrainBody/CollisionShape3D");
		_rocksContainer = GetNode<Node3D>("Rocks");
		_robot = GetNodeOrNull<CharacterBody3D>("Robot");
		_targetJeep = GetNodeOrNull<CharacterBody3D>("TargetJeep");

		SetupNoise();
		GenerateTerrain();
		SpawnRocks();
		SpawnScree();

		if (!Engine.IsEditorHint())
		{
			if (_robot != null)
			{
				_robot.Position = new Vector3(0.0f, 0.2f, 0.0f);
			}
			if (_targetJeep != null)
			{
				Vector3 jeepPos = _targetJeep.Position;
				jeepPos.Y = GetHeightAt(jeepPos.X, jeepPos.Z);
				_targetJeep.Position = jeepPos;
				AlignNodeToTerrain(_targetJeep, 1.0f);
			}
		}
	}

	public override void _Notification(int what)
	{
		if (!Engine.IsEditorHint())
		{
			return;
		}

		if (what == NotificationEditorPreSave)
		{
			if (IsInstanceValid(_terrainMeshInstance))
			{
				_cachedTerrainMesh = _terrainMeshInstance.Mesh;
				_terrainMeshInstance.Mesh = null;
			}
			if (IsInstanceValid(_terrainCollision))
			{
				_cachedTerrainShape = _terrainCollision.Shape;
				_terrainCollision.Shape = null;
			}
		}
		else if (what == NotificationEditorPostSave)
		{
			if (IsInstanceValid(_terrainMeshInstance) && _cachedTerrainMesh != null)
			{
				_terrainMeshInstance.Mesh = _cachedTerrainMesh;
			}
			if (IsInstanceValid(_terrainCollision) && _cachedTerrainShape != null)
			{
				_terrainCollision.Shape = _cachedTerrainShape;
			}
		}
	}

	private void SetupNoise()
	{
		_noise = new FastNoiseLite
		{
			Seed = NoiseSeed,
			NoiseType = FastNoiseLite.NoiseTypeEnum.SimplexSmooth,
			Frequency = NoiseFrequency,
			FractalOctaves = 4,
			FractalGain = 0.5f,
		};

		_detailNoise = new FastNoiseLite
		{
			Seed = NoiseSeed + 77,
			NoiseType = FastNoiseLite.NoiseTypeEnum.Cellular,
			Frequency = DetailFrequency,
			CellularDistanceFunction = FastNoiseLite.CellularDistanceFunctionEnum.Euclidean,
			CellularReturnType = FastNoiseLite.CellularReturnTypeEnum.Distance2Sub,
		};
	}

	private float GetEdgeFactor(float x, float z)
	{
		float distFromCenter = new Vector2(x, z).Length();
		float edgeFactor = Mathf.Clamp((distFromCenter - FlatSpawnRadius) / 14.0f, 0.0f, 1.0f);
		return Mathf.SmoothStep(0.0f, 1.0f, edgeFactor);
	}

	private float GetHeightAt(float x, float z)
	{
		float edgeFactor = GetEdgeFactor(x, z);
		float n = (_noise.GetNoise2D(x, z) + 1.0f) * 0.5f;
		float detail = _detailNoise.GetNoise2D(x, z) * DetailHeight;
		return (n * HillHeight + detail) * edgeFactor;
	}

	public void AlignNodeToTerrain(Node3D target, float alignSpeed = 1.0f)
	{
		Vector3 p = target.GlobalPosition;
		const float eps = 0.35f;

		float hL = GetHeightAt(p.X - eps, p.Z);
		float hR = GetHeightAt(p.X + eps, p.Z);
		float hB = GetHeightAt(p.X, p.Z - eps);
		float hF = GetHeightAt(p.X, p.Z + eps);

		Vector3 tangentX = new Vector3(eps * 2.0f, hR - hL, 0.0f);
		Vector3 tangentZ = new Vector3(0.0f, hF - hB, eps * 2.0f);
		Vector3 floorNormal = tangentZ.Cross(tangentX);

		Vector3 currentScale = target.Scale;
		Basis blendedBasis = AlignBasisToNormal(target.GlobalTransform.Basis, floorNormal, alignSpeed);
		Transform3D globalTransform = target.GlobalTransform;
		globalTransform.Basis = blendedBasis.Scaled(currentScale);
		target.GlobalTransform = globalTransform;
	}

	public void align_node_to_terrain(Node3D target, float alignSpeed = 1.0f)
	{
		AlignNodeToTerrain(target, alignSpeed);
	}

	private static Basis AlignBasisToNormal(Basis currentBasis, Vector3 targetNormal, float weight)
	{
		if (targetNormal.LengthSquared() < 0.0001f)
		{
			return currentBasis;
		}

		Vector3 normal = targetNormal.Normalized();
		Basis ortho = currentBasis.Orthonormalized();
		Vector3 right = (-ortho.Z).Cross(normal);
		if (right.LengthSquared() < 0.0001f)
		{
			return currentBasis;
		}

		right = right.Normalized();
		Vector3 alignedForward = normal.Cross(right).Normalized();
		Basis targetBasis = new Basis(right, normal, -alignedForward).Orthonormalized();
		if (weight >= 1.0f)
		{
			return targetBasis;
		}

		return ortho.Slerp(targetBasis, Mathf.Clamp(weight, 0.0f, 1.0f));
	}

	private StandardMaterial3D CreateTerrainMaterial()
	{
		FastNoiseLite surfaceNoise = new FastNoiseLite
		{
			Seed = NoiseSeed + 211,
			NoiseType = FastNoiseLite.NoiseTypeEnum.Cellular,
			Frequency = 0.09f,
			FractalOctaves = 4,
			FractalGain = 0.55f,
		};

		Gradient ramp = new Gradient
		{
			Colors = new[]
			{
				new Color(0.72f, 0.71f, 0.68f),
				new Color(0.92f, 0.91f, 0.88f),
				new Color(1.0f, 0.99f, 0.96f),
			},
		};

		NoiseTexture2D albedoTex = new NoiseTexture2D
		{
			Width = 512,
			Height = 512,
			Seamless = true,
			Noise = surfaceNoise,
			ColorRamp = ramp,
		};

		NoiseTexture2D bumpTex = new NoiseTexture2D
		{
			Width = 512,
			Height = 512,
			Seamless = true,
			AsNormalMap = true,
			BumpStrength = 6.5f,
			Noise = surfaceNoise,
		};

		return new StandardMaterial3D
		{
			VertexColorUseAsAlbedo = true,
			AlbedoTexture = albedoTex,
			NormalEnabled = true,
			NormalTexture = bumpTex,
			NormalScale = 0.85f,
			Uv1Scale = new Vector3(26.0f, 26.0f, 26.0f),
			Roughness = 0.92f,
			Metallic = 0.04f,
		};
	}

	private void GenerateTerrain()
	{
		PlaneMesh plane = new PlaneMesh
		{
			Size = new Vector2(TerrainSize, TerrainSize),
			SubdivideWidth = Subdivisions,
			SubdivideDepth = Subdivisions,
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
		float safeHill = Mathf.Max(HillHeight, 0.01f);

		for (int i = 0; i < vertices.Length; i++)
		{
			Vector3 v = vertices[i];
			float h = GetHeightAt(v.X, v.Z);
			v.Y = h;
			vertices[i] = v;

			float heightRatio = Mathf.Clamp(h / safeHill, 0.0f, 1.0f);
			Color baseCol = heightRatio < 0.5f
				? colValley.Lerp(colMid, heightRatio * 2.0f)
				: colMid.Lerp(colRidge, (heightRatio - 0.5f) * 2.0f);

			float gravelPatch = Mathf.Clamp((_detailNoise.GetNoise2D(v.X * 1.4f, v.Z * 1.4f) + 0.2f) * 1.1f, 0.0f, 1.0f);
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
		finalMesh.SurfaceSetMaterial(0, CreateTerrainMaterial());

		_terrainMeshInstance.Mesh = finalMesh;
		_terrainCollision.Shape = finalMesh.CreateTrimeshShape();
	}

	private void SpawnRocks()
	{
		_rockCenters.Clear();
		foreach (Node child in _rocksContainer.GetChildren())
		{
			child.QueueFree();
		}

		RandomNumberGenerator rng = new RandomNumberGenerator
		{
			Seed = (ulong)(NoiseSeed + 100),
		};

		ArrayMesh[] rockVariants = new ArrayMesh[3];
		ConvexPolygonShape3D[] collisionVariants = new ConvexPolygonShape3D[3];
		for (int vIdx = 0; vIdx < 3; vIdx++)
		{
			ArrayMesh rockMesh = CreateProceduralRockMesh(NoiseSeed + vIdx * 31);
			rockVariants[vIdx] = rockMesh;
			collisionVariants[vIdx] = rockMesh.CreateConvexShape();
		}

		StandardMaterial3D rockMat = new StandardMaterial3D
		{
			AlbedoColor = new Color(0.38f, 0.37f, 0.35f),
			Roughness = 0.92f,
			Metallic = 0.05f,
		};

		float halfLimit = (TerrainSize * 0.5f) - 8.0f;
		int placed = 0;
		int attempts = 0;

		while (placed < RockCount && attempts < RockCount * 10)
		{
			attempts++;
			float rx = rng.RandfRange(-halfLimit, halfLimit);
			float rz = rng.RandfRange(-halfLimit, halfLimit);

			if (new Vector2(rx, rz).Length() < RockClearRadius)
			{
				continue;
			}

			float ry = GetHeightAt(rx, rz);
			int variantIdx = rng.RandiRange(0, rockVariants.Length - 1);
			float baseS = rng.RandfRange(MinRockScale, MaxRockScale);
			Vector3 rockScale = new Vector3(
				baseS * rng.RandfRange(0.85f, 1.35f),
				baseS * rng.RandfRange(0.65f, 1.25f),
				baseS * rng.RandfRange(0.85f, 1.35f));

			StaticBody3D rockBody = new StaticBody3D
			{
				Name = $"Rock_{placed}",
				Position = new Vector3(rx, ry - 0.15f * rockScale.Y, rz),
				Rotation = new Vector3(
					rng.RandfRange(-0.15f, 0.15f),
					rng.RandfRange(0.0f, Mathf.Tau),
					rng.RandfRange(-0.15f, 0.15f)),
				Scale = rockScale,
			};

			MeshInstance3D meshInst = new MeshInstance3D
			{
				Mesh = rockVariants[variantIdx],
				MaterialOverride = rockMat,
			};
			rockBody.AddChild(meshInst);

			CollisionShape3D colShape = new CollisionShape3D
			{
				Shape = collisionVariants[variantIdx],
			};
			rockBody.AddChild(colShape);

			_rocksContainer.AddChild(rockBody);
			_rockCenters.Add((new Vector2(rx, rz), Mathf.Max(rockScale.X, rockScale.Z)));
			placed++;
		}
	}

	private void SpawnScree()
	{
		if (ScreeCount <= 0)
		{
			return;
		}

		RandomNumberGenerator rng = new RandomNumberGenerator
		{
			Seed = (ulong)(NoiseSeed + 303),
		};

		ArrayMesh screeMesh = CreateProceduralRockMesh(NoiseSeed + 509, 6, 4);
		StandardMaterial3D screeMat = new StandardMaterial3D
		{
			VertexColorUseAsAlbedo = true,
			Roughness = 0.94f,
			Metallic = 0.04f,
		};

		MultiMesh multimesh = new MultiMesh
		{
			TransformFormat = MultiMesh.TransformFormatEnum.Transform3D,
			UseColors = true,
			Mesh = screeMesh,
			InstanceCount = ScreeCount,
		};

		Color[] palette =
		{
			new Color(0.33f, 0.32f, 0.30f),
			new Color(0.41f, 0.39f, 0.36f),
			new Color(0.47f, 0.44f, 0.40f),
			new Color(0.29f, 0.29f, 0.27f),
		};

		float halfLimit = (TerrainSize * 0.5f) - 3.0f;
		int placed = 0;
		int attempts = 0;

		while (placed < ScreeCount && attempts < ScreeCount * 8)
		{
			attempts++;
			float sx;
			float sz;

			if (_rockCenters.Count > 0 && rng.Randf() < ScreeRockClusterChance)
			{
				(Vector2 center, float rockR) = _rockCenters[rng.RandiRange(0, _rockCenters.Count - 1)];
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

			if (new Vector2(sx, sz).Length() < ScreeClearRadius)
			{
				continue;
			}

			float sy = GetHeightAt(sx, sz);
			float baseS = rng.RandfRange(MinScreeScale, MaxScreeScale);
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

		MultiMeshInstance3D screeInstance = new MultiMeshInstance3D
		{
			Name = "LooseScree",
			Multimesh = multimesh,
			MaterialOverride = screeMat,
		};
		_rocksContainer.AddChild(screeInstance);
	}

	private static ArrayMesh CreateProceduralRockMesh(int rockSeed, int radialSegs = 10, int ringCount = 6)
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
}
