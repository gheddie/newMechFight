using Godot;

[GlobalClass]
public partial class PlaygroundCs : BaseLevelCs
{
	private static readonly PackedScene TargetDroneScene =
		GD.Load<PackedScene>("res://scene/combat_entity/enemy/drone/target_drone.tscn");
	private static readonly PackedScene TargetJeepScene =
		GD.Load<PackedScene>("res://scene/combat_entity/enemy/jeep/target_jeep.tscn");

	[ExportGroup("Drohnen-Spawner")]
	[Export] public bool DronesCanMove { get; set; } = true;
	[Export] public Vector2 SpawnAreaX { get; set; } = new Vector2(-15.0f, 15.0f);
	[Export] public Vector2 SpawnAreaZ { get; set; } = new Vector2(-15.0f, 15.0f);
	[Export] public Vector2 SpawnHeightRange { get; set; } = new Vector2(1.2f, 4.5f);
	[Export] public float MinDistanceToRobot { get; set; } = 4.0f;

	private CsgBox3D _floorMesh;
	private Node3D _markersNode;
	private Node3D _robotNode;
	private Button _spawnButton;

	public override void _Ready()
	{
		base._Ready();
		_floorMesh = GetNode<CsgBox3D>("Floor");
		_markersNode = GetNode<Node3D>("Markers");
		_robotNode = GetNodeOrNull<Node3D>("Robot");
		_spawnButton = GetNodeOrNull<Button>("UI/SpawnDroneButton");

		ApplyCalibrationGrid();
		SpawnDistanceMarkers();
		GetTree().SetGroup("target_drones", "movement_enabled", DronesCanMove);

		if (_spawnButton != null)
		{
			_spawnButton.Pressed += OnSpawnDronePressed;
		}
	}

	public override void _UnhandledInput(InputEvent @event)
	{
		if (@event is InputEventKey keyEvent && keyEvent.Pressed && keyEvent.Keycode == Key.T)
		{
			Engine.TimeScale = Mathf.IsEqualApprox((float)Engine.TimeScale, 1.0f) ? 0.25 : 1.0;
			GD.Print("Zeitlupe aktiv: ", Engine.TimeScale < 1.0);
		}
	}

	private void OnSpawnDronePressed()
	{
		Node3D drone = TargetDroneScene.Instantiate<Node3D>();
		drone.Set("movement_enabled", DronesCanMove);
		drone.Position = GetRandomSpawnPosition();
		AddChild(drone);
		RegisterEnemy(drone);

		Node3D jeep = TargetJeepScene.Instantiate<Node3D>();
		jeep.Set("movement_enabled", DronesCanMove);
		Vector3 jeepPos = GetRandomSpawnPosition();
		jeepPos.Y = 0.0f;
		jeep.Position = jeepPos;
		AddChild(jeep);
		RegisterEnemy(jeep);
	}

	private Vector3 GetRandomSpawnPosition()
	{
		Vector3 robotPos = IsInstanceValid(_robotNode) ? _robotNode.GlobalPosition : Vector3.Zero;
		Vector3 candidate = Vector3.Zero;

		for (int attempt = 0; attempt < 25; attempt++)
		{
			float rx = (float)GD.RandRange(SpawnAreaX.X, SpawnAreaX.Y);
			float rz = (float)GD.RandRange(SpawnAreaZ.X, SpawnAreaZ.Y);
			float ry = (float)GD.RandRange(SpawnHeightRange.X, SpawnHeightRange.Y);
			candidate = new Vector3(rx, ry, rz);

			float dist2D = new Vector2(candidate.X, candidate.Z)
				.DistanceTo(new Vector2(robotPos.X, robotPos.Z));
			if (dist2D >= MinDistanceToRobot)
			{
				break;
			}
		}

		return candidate;
	}

	private void ApplyCalibrationGrid()
	{
		const int size = 100;
		byte[] data = new byte[size * size * 3];

		byte[] colLight = { 71, 77, 84 };
		byte[] colDark = { 56, 61, 69 };
		byte[] colSubgrid = { 89, 97, 107 };
		byte[] colBorder = { 242, 140, 26 };

		for (int y = 0; y < size; y++)
		{
			for (int x = 0; x < size; x++)
			{
				byte[] col;
				if (x == 0 || y == 0)
				{
					col = colBorder;
				}
				else if (x % 10 == 0 || y % 10 == 0)
				{
					col = colSubgrid;
				}
				else if ((x < 50 && y < 50) || (x >= 50 && y >= 50))
				{
					col = colLight;
				}
				else
				{
					col = colDark;
				}

				int idx = (y * size + x) * 3;
				data[idx] = col[0];
				data[idx + 1] = col[1];
				data[idx + 2] = col[2];
			}
		}

		Image img = Image.CreateFromData(size, size, false, Image.Format.Rgb8, data);
		ImageTexture tex = ImageTexture.CreateFromImage(img);
		StandardMaterial3D mat = new StandardMaterial3D
		{
			AlbedoTexture = tex,
			TextureFilter = BaseMaterial3D.TextureFilterEnum.Nearest,
			Uv1Triplanar = true,
		};
		_floorMesh.Material = mat;
	}

	private void SpawnDistanceMarkers()
	{
		CylinderMesh postMesh = new CylinderMesh
		{
			TopRadius = 0.02f,
			BottomRadius = 0.02f,
			Height = 0.4f,
		};

		StandardMaterial3D matMajor = new StandardMaterial3D
		{
			AlbedoColor = new Color(1.0f, 0.4f, 0.1f),
		};

		StandardMaterial3D matMinor = new StandardMaterial3D
		{
			AlbedoColor = new Color(0.2f, 0.8f, 1.0f),
		};

		float[] xSides = { -1.2f, 1.2f };
		for (int z = -18; z <= 18; z++)
		{
			if (z == 0)
			{
				continue;
			}

			foreach (float xSide in xSides)
			{
				MeshInstance3D marker = new MeshInstance3D
				{
					Mesh = postMesh,
					Position = new Vector3(xSide, 0.2f, z),
					MaterialOverride = z % 5 == 0 ? matMajor : matMinor,
				};
				_markersNode.AddChild(marker);
			}
		}
	}
}
