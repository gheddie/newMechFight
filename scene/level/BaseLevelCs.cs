using System.Collections.Generic;
using Godot;

[GlobalClass]
public partial class BaseLevelCs : Node3D
{
	private bool _levelEnded = false;
	private CanvasLayer _endUiLayer = null;
	private readonly List<Node> _registeredEnemies = new List<Node>();
	private bool _hadEnemies = false;

	public override void _Ready()
	{
		if (Engine.IsEditorHint())
		{
			return;
		}
		RegisterExistingEnemies(this);
	}

	public void RegisterExistingEnemies(Node root = null)
	{
		Node targetRoot = root ?? this;
		foreach (Node child in targetRoot.GetChildren())
		{
			if (IsEnemyNode(child))
			{
				RegisterEnemy(child);
			}
			RegisterExistingEnemies(child);
		}
	}

	public void RegisterEnemy(Node enemy)
	{
		if (!IsInstanceValid(enemy) || _registeredEnemies.Contains(enemy))
		{
			return;
		}

		_registeredEnemies.Add(enemy);
		_hadEnemies = true;
		enemy.Connect(
			Node.SignalName.TreeExiting,
			Callable.From(() => UnregisterEnemy(enemy)),
			(uint)ConnectFlags.OneShot);
	}

	public void register_enemy(Node enemy)
	{
		RegisterEnemy(enemy);
	}

	public void UnregisterEnemy(Node enemy)
	{
		if (!_registeredEnemies.Contains(enemy))
		{
			return;
		}

		_registeredEnemies.Remove(enemy);
		if (_hadEnemies && _registeredEnemies.Count == 0 && !_levelEnded && IsInsideTree())
		{
			SuceedLevel();
		}
	}

	public void unregister_enemy(Node enemy)
	{
		UnregisterEnemy(enemy);
	}

	protected virtual bool IsEnemyNode(Node node)
	{
		if (node == this || node.IsInGroup("player"))
		{
			return false;
		}

		bool isCombatEntity = node.GetScript().VariantType != Variant.Type.Nil
			&& node.GetClass() == "CombatEntity";
		return isCombatEntity
			|| node.IsInGroup("target_drones")
			|| node.IsInGroup("enemies");
	}

	public void FailLevel()
	{
		CallDeferred(MethodName.ShowEndOverlay, "MECH ZERSTÖRT", new Color(1.0f, 0.25f, 0.22f, 1.0f));
	}

	public void fail_level()
	{
		FailLevel();
	}

	public void _fail_level()
	{
		FailLevel();
	}

	public void SuceedLevel()
	{
		CallDeferred(MethodName.ShowEndOverlay, "Erfolg", new Color(0.25f, 1.0f, 0.45f, 1.0f));
	}

	public void suceed_level()
	{
		SuceedLevel();
	}

	private void ShowEndOverlay(string titleText, Color titleColor)
	{
		if (_levelEnded)
		{
			return;
		}
		_levelEnded = true;

		Engine.TimeScale = 1.0;
		Input.MouseMode = Input.MouseModeEnum.Visible;

		_endUiLayer = new CanvasLayer
		{
			Name = "EndOverlay",
			Layer = 100,
			ProcessMode = ProcessModeEnum.Always,
		};
		GetTree().Root.AddChild(_endUiLayer);

		ColorRect backdrop = new ColorRect
		{
			Color = new Color(0.04f, 0.02f, 0.02f, 0.68f),
			Size = GetViewport().GetVisibleRect().Size,
		};
		_endUiLayer.AddChild(backdrop);
		backdrop.SetAnchorsAndOffsetsPreset(Control.LayoutPreset.FullRect);

		CenterContainer center = new CenterContainer
		{
			Size = backdrop.Size,
		};
		backdrop.AddChild(center);
		center.SetAnchorsAndOffsetsPreset(Control.LayoutPreset.FullRect);

		VBoxContainer box = new VBoxContainer
		{
			Alignment = BoxContainer.AlignmentMode.Center,
		};
		box.AddThemeConstantOverride("separation", 16);
		center.AddChild(box);

		Label title = new Label
		{
			Text = titleText,
			HorizontalAlignment = HorizontalAlignment.Center,
		};
		title.AddThemeFontSizeOverride("font_size", 32);
		title.AddThemeColorOverride("font_color", titleColor);
		box.AddChild(title);

		Button restartButton = new Button
		{
			Text = "Neu starten",
			CustomMinimumSize = new Vector2(200.0f, 44.0f),
		};
		restartButton.Pressed += OnRestartPressed;
		box.AddChild(restartButton);
		restartButton.GrabFocus();

		GetTree().Paused = true;
	}

	private void OnRestartPressed()
	{
		if (IsInstanceValid(_endUiLayer))
		{
			_endUiLayer.QueueFree();
		}
		GetTree().Paused = false;
		Engine.TimeScale = 1.0;
		GetTree().ReloadCurrentScene();
	}
}
