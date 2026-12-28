using Godot;

public partial class newrobot : CharacterBody3D
{
	[Export] public float TurnSpeed { get; set; } = 1.6f;
	[Export] public float BlendTime { get; set; } = 0.2f;
	[Export] public float EmissionEnergy { get; set; } = 3.5f;

	/// <summary>
	/// Falls der Roboter beim Drücken von "vorwärts" rückwärts läuft, auf -1.0f stellen.
	/// </summary>
	[Export] public float ForwardSign { get; set; } = 1.0f;

	private float _gravity;
	private Node3D _modelRoot;
	private Vector3 _modelBaseLocalPos;
	private AnimationPlayer _animPlayer;

	private Animation _walkAnim;
	private int _pelvisTrackIdx = -1;
	private Vector3 _pelvisStartModel = Vector3.Zero;
	private Vector3 _walkCycleDeltaModel = Vector3.Zero;
	private Vector3 _appliedCycleOffsetModel = Vector3.Zero;

	public override void _Ready()
	{
		_gravity = ProjectSettings.GetSetting("physics/3d/default_gravity").AsSingle();
		_modelRoot = GetNode<Node3D>("NewRobot");
		_modelBaseLocalPos = _modelRoot.Position;
		_animPlayer = _modelRoot.FindChild("AnimationPlayer", recursive: true, owned: false) as AnimationPlayer;

		if (_animPlayer != null)
		{
			// Synchron mit _PhysicsProcess auswerten, damit kein 1-Frame-Blitzer beim Loop entsteht
			_animPlayer.CallbackModeProcess = AnimationMixer.AnimationCallbackModeProcess.Physics;
		}

		SetupLoopModes();
		CacheWalkRootOffset();
		EnableLightEmission(_modelRoot);
		PlayAnim("Idle");
	}

	public override void _PhysicsProcess(double delta)
	{
		float dt = (float)delta;
		float turnInput = Input.GetAxis("ui_right", "ui_left");
		float moveInput = Input.GetAxis("ui_down", "ui_up");

		if (Mathf.Abs(turnInput) > 0.01f)
		{
			RotateY(turnInput * TurnSpeed * dt);
		}

		UpdateAnimation(moveInput, turnInput);
		UpdateContinuousWalkMotion();

		Vector3 vel = Velocity;
		vel.X = 0.0f;
		vel.Z = 0.0f;
		if (!IsOnFloor())
		{
			vel.Y -= _gravity * dt;
		}
		else if (vel.Y < 0.0f)
		{
			vel.Y = 0.0f;
		}

		Velocity = vel;
		MoveAndSlide();
	}

	private void UpdateAnimation(float moveInput, float turnInput)
	{
		if (moveInput > 0.05f)
		{
			PlayAnim("Walk", 1.0f);
		}
		else if (moveInput < -0.05f)
		{
			PlayAnim("Walk", -1.0f);
		}
		else if (Mathf.Abs(turnInput) > 0.05f)
		{
			PlayAnim("StepInPlace", 1.0f);
		}
		else
		{
			PlayAnim("Idle", 1.0f);
		}
	}

	private void PlayAnim(string animName, float speed = 1.0f)
	{
		if (_animPlayer == null || !_animPlayer.HasAnimation(animName))
		{
			return;
		}

		string prevAnim = _animPlayer.CurrentAnimation;
		if (prevAnim == "Walk" && animName != "Walk")
		{
			_modelRoot.Position = _modelBaseLocalPos;
			_appliedCycleOffsetModel = Vector3.Zero;
		}

		if (prevAnim != animName)
		{
			if (animName == "Walk")
			{
				_animPlayer.Play("Walk", BlendTime, speed, fromEnd: speed < 0.0f);
				_appliedCycleOffsetModel = SamplePelvisOffset(_animPlayer.CurrentAnimationPosition);
				_modelRoot.Position = _modelBaseLocalPos - (_appliedCycleOffsetModel * ForwardSign);
			}
			else
			{
				_animPlayer.Play(animName, BlendTime, speed);
			}
		}
		else
		{
			_animPlayer.SpeedScale = speed;
		}
	}

	private Vector3 SamplePelvisOffset(double timePos)
	{
		if (_walkAnim == null || _pelvisTrackIdx < 0)
		{
			return Vector3.Zero;
		}

		Vector3 pos = _walkAnim.PositionTrackInterpolate(_pelvisTrackIdx, timePos);
		Vector3 offset = pos - _pelvisStartModel;
		offset.Y = 0.0f;
		return offset;
	}

	private void UpdateContinuousWalkMotion()
	{
		if (_pelvisTrackIdx < 0 || _animPlayer == null || _animPlayer.CurrentAnimation != "Walk")
		{
			return;
		}

		Vector3 currentOffsetModel = SamplePelvisOffset(_animPlayer.CurrentAnimationPosition);
		Vector3 stepDeltaModel = currentOffsetModel - _appliedCycleOffsetModel;

		float cycleLenSq = _walkCycleDeltaModel.LengthSquared();
		if (cycleLenSq > 0.0001f)
		{
			if (_animPlayer.SpeedScale >= 0.0f && stepDeltaModel.Dot(_walkCycleDeltaModel) < -0.5f * cycleLenSq)
			{
				stepDeltaModel += _walkCycleDeltaModel;
			}
			else if (_animPlayer.SpeedScale < 0.0f && stepDeltaModel.Dot(_walkCycleDeltaModel) > 0.5f * cycleLenSq)
			{
				stepDeltaModel -= _walkCycleDeltaModel;
			}
		}

		GlobalPosition += GlobalTransform.Basis * (stepDeltaModel * ForwardSign);
		_modelRoot.Position = _modelBaseLocalPos - (currentOffsetModel * ForwardSign);
		_appliedCycleOffsetModel = currentOffsetModel;
	}

	private void CacheWalkRootOffset()
	{
		if (_animPlayer == null || !_animPlayer.HasAnimation("Walk"))
		{
			return;
		}

		_walkAnim = _animPlayer.GetAnimation("Walk");
		int trackCount = _walkAnim.GetTrackCount();

		for (int t = 0; t < trackCount; t++)
		{
			if (_walkAnim.TrackGetType(t) != Animation.TrackType.Position3D)
			{
				continue;
			}

			string path = _walkAnim.TrackGetPath(t).ToString();
			if (!path.Contains("bone.pelvis.center"))
			{
				continue;
			}

			if (_walkAnim.TrackGetKeyCount(t) >= 2)
			{
				_pelvisTrackIdx = t;
				_pelvisStartModel = _walkAnim.PositionTrackInterpolate(t, 0.0);
				Vector3 endPos = _walkAnim.PositionTrackInterpolate(t, _walkAnim.Length);
				Vector3 delta = endPos - _pelvisStartModel;
				delta.Y = 0.0f;
				_walkCycleDeltaModel = delta;
			}
			break;
		}
	}

	private void SetupLoopModes()
	{
		if (_animPlayer == null)
		{
			return;
		}

		string[] loopAnims = { "Idle", "StepInPlace", "Walk" };
		foreach (string animName in loopAnims)
		{
			if (_animPlayer.HasAnimation(animName))
			{
				_animPlayer.GetAnimation(animName).LoopMode = Animation.LoopModeEnum.Linear;
			}
		}
	}

	private void EnableLightEmission(Node node)
	{
		if (node is MeshInstance3D meshInstance &&
			meshInstance.Name.ToString().Contains(".light.") &&
			meshInstance.Mesh != null)
		{
			int surfaceCount = meshInstance.Mesh.GetSurfaceCount();
			for (int i = 0; i < surfaceCount; i++)
			{
				if (meshInstance.GetActiveMaterial(i) is BaseMaterial3D baseMat)
				{
					var lightMat = (BaseMaterial3D)baseMat.Duplicate();
					lightMat.EmissionEnabled = true;
					lightMat.Emission = lightMat.AlbedoColor;
					lightMat.EmissionEnergyMultiplier = EmissionEnergy;
					meshInstance.SetSurfaceOverrideMaterial(i, lightMat);
				}
			}
		}

		foreach (Node child in node.GetChildren())
		{
			EnableLightEmission(child);
		}
	}
}
