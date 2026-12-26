#Requires -Version 5.1
<#
.SYNOPSIS
    Windows Server Patch Management Tool
.DESCRIPTION
    A WPF-based GUI tool for scanning, installing Windows Updates,
    and managing reboots across AD-joined Windows Servers.
    Credentials are requested once at launch and reused for the session.
.NOTES
    Run as: powershell -ExecutionPolicy Bypass -File ServerPatchTool.ps1
#>

# -- Assemblies ----------------------------------------------------------------
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

# -- Persistent server list file ----------------------------------------------
$script:DataFile = Join-Path $PSScriptRoot "servers.json"

# Credentials live under the user profile rather than next to the script: the
# DPAPI blob is scoped to this Windows account, so the file belongs with the
# account, not with a tool folder that may sit on a share.
$script:CredDir  = Join-Path $env:LOCALAPPDATA "ServerPatchTool"
$script:CredFile = Join-Path $script:CredDir "credentials.json"

# -- Log file -----------------------------------------------------------------
# One file per day next to the script. The in-window log is cleared on close,
# which left no record of what was patched during a change window.
$script:LogDir  = Join-Path $PSScriptRoot "logs"
$script:LogFile = Join-Path $script:LogDir ("ServerPatchTool_{0}.log" -f (Get-Date -Format 'yyyyMMdd'))
if (-not (Test-Path -LiteralPath $script:LogDir)) {
    New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null
}

# -- XAML UI Definition --------------------------------------------------------
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Server Patch Tool" Height="720" Width="1240"
        MinHeight="600" MinWidth="1000"
        WindowStartupLocation="CenterScreen"
        Background="#1e1e2e" Foreground="#cdd6f4">

    <Window.Resources>
        <!-- Dark theme styles -->
        <Style TargetType="Button">
            <Setter Property="Background" Value="#45475a"/>
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Setter Property="BorderBrush" Value="#585b70"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="14,7"/>
            <Setter Property="Margin" Value="3"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#585b70"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#6c7086"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#313244"/>
                                <Setter Property="Foreground" Value="#585b70"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="AccentButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="#89b4fa"/>
            <Setter Property="Foreground" Value="#1e1e2e"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" Background="{TemplateBinding Background}"
                                BorderThickness="0" CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#b4d0fb"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#74c7ec"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#313244"/>
                                <Setter Property="Foreground" Value="#585b70"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="#f38ba8"/>
            <Setter Property="Foreground" Value="#1e1e2e"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" Background="{TemplateBinding Background}"
                                BorderThickness="0" CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#f5a3b8"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#eba0ac"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#313244"/>
                                <Setter Property="Foreground" Value="#585b70"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SuccessButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
            <Setter Property="Background" Value="#a6e3a1"/>
            <Setter Property="Foreground" Value="#1e1e2e"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="border" Background="{TemplateBinding Background}"
                                BorderThickness="0" CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#b8edb4"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="border" Property="Background" Value="#94e2d5"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="border" Property="Background" Value="#313244"/>
                                <Setter Property="Foreground" Value="#585b70"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="TextBox">
            <Setter Property="Background" Value="#313244"/>
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Setter Property="BorderBrush" Value="#585b70"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="6,4"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="CaretBrush" Value="#cdd6f4"/>
        </Style>

        <!-- The stock ComboBox template ignores Background and paints its own
             light-grey face, so the light text on it was all but invisible.
             This template draws the whole control in the dark theme. -->
        <Style TargetType="ComboBox">
            <Setter Property="Background" Value="#313244"/>
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Setter Property="BorderBrush" Value="#585b70"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Padding" Value="6,4"/>
            <Setter Property="Height" Value="28"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton Focusable="False" ClickMode="Press"
                                          IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border x:Name="face" Background="#313244" BorderBrush="#585b70"
                                                BorderThickness="1" CornerRadius="4">
                                            <Path x:Name="arrow" Data="M 0 0 L 4 4 L 8 0 Z" Fill="#a6adc8"
                                                  HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,7,0"/>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="face" Property="BorderBrush" Value="#89b4fa"/>
                                            </Trigger>
                                            <Trigger Property="IsChecked" Value="True">
                                                <Setter TargetName="face" Property="BorderBrush" Value="#89b4fa"/>
                                            </Trigger>
                                            <Trigger Property="IsEnabled" Value="False">
                                                <Setter TargetName="face" Property="Background" Value="#252536"/>
                                                <Setter TargetName="face" Property="BorderBrush" Value="#45475a"/>
                                                <Setter TargetName="arrow" Property="Fill" Value="#585b70"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter IsHitTestVisible="False" Margin="8,0,20,0"
                                              HorizontalAlignment="Left" VerticalAlignment="Center"
                                              Content="{TemplateBinding SelectionBoxItem}"
                                              ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                              ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"/>
                            <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True"
                                   Focusable="False" PopupAnimation="Slide"
                                   IsOpen="{TemplateBinding IsDropDownOpen}">
                                <Border Background="#313244" BorderBrush="#585b70" BorderThickness="1"
                                        CornerRadius="4" Margin="0,2,0,0" Padding="0,2"
                                        MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"
                                        MaxHeight="{TemplateBinding MaxDropDownHeight}">
                                    <ScrollViewer>
                                        <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Foreground" Value="#585b70"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ComboBoxItem">
            <Setter Property="Background" Value="#313244"/>
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Setter Property="Padding" Value="8,3"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="row" Background="{TemplateBinding Background}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter Property="Foreground" Value="#89b4fa"/>
                                <Setter Property="FontWeight" Value="SemiBold"/>
                            </Trigger>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="row" Property="Background" Value="#45475a"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>

        <Style TargetType="DataGrid">
            <Setter Property="Background" Value="#181825"/>
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Setter Property="BorderBrush" Value="#45475a"/>
            <Setter Property="RowBackground" Value="#1e1e2e"/>
            <Setter Property="AlternatingRowBackground" Value="#232336"/>
            <Setter Property="GridLinesVisibility" Value="Horizontal"/>
            <Setter Property="HorizontalGridLinesBrush" Value="#313244"/>
            <Setter Property="HeadersVisibility" Value="Column"/>
            <Setter Property="SelectionMode" Value="Extended"/>
            <Setter Property="FontSize" Value="13"/>
        </Style>

        <Style TargetType="DataGridColumnHeader">
            <Setter Property="Background" Value="#313244"/>
            <Setter Property="Foreground" Value="#a6adc8"/>
            <Setter Property="Padding" Value="8,6"/>
            <Setter Property="BorderBrush" Value="#45475a"/>
            <Setter Property="BorderThickness" Value="0,0,1,1"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="13"/>
        </Style>

        <Style TargetType="DataGridRow">
            <Setter Property="Foreground" Value="#cdd6f4"/>
            <Style.Triggers>
                <Trigger Property="IsSelected" Value="True">
                    <Setter Property="Background" Value="#45475a"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style TargetType="DataGridCell">
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="6,4"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="DataGridCell">
                        <Border Background="{TemplateBinding Background}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsSelected" Value="True">
                    <Setter Property="Background" Value="#45475a"/>
                    <Setter Property="Foreground" Value="#cdd6f4"/>
                </Trigger>
            </Style.Triggers>
        </Style>
    </Window.Resources>

    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="140"/>
        </Grid.RowDefinitions>

        <!-- Header -->
        <Border Grid.Row="0" Margin="0,0,0,12">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="&#x1F6E1;" FontSize="24" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBlock Text="Server Patch Tool" FontSize="22" FontWeight="Bold"
                               Foreground="#89b4fa" VerticalAlignment="Center"/>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock x:Name="txtCredentialStatus" Text="No credentials"
                               Foreground="#f38ba8" VerticalAlignment="Center" Margin="0,0,10,0" FontSize="13"/>
                    <CheckBox x:Name="chkRememberCredentials" Content="Remember"
                              Margin="0,0,10,0" FontSize="12" VerticalAlignment="Center"
                              ToolTip="Save credentials for the next launch. Encrypted for your Windows account on this computer only - the file is useless elsewhere."/>
                    <!-- The four credential actions live in a drop-down so the header
                         fits a small screen. The menu items keep the names the
                         Click handlers are wired to. -->
                    <Button x:Name="btnCredentialsMenu" Content="Credentials &#x25BE;" FontSize="12"
                            ToolTip="Add, manage, change the password of, or test a credential">
                        <Button.ContextMenu>
                            <ContextMenu>
                                <MenuItem x:Name="btnAddCredential" Header="Add Credential..."
                                          ToolTip="Add a new credential set (domain\username)"/>
                                <MenuItem x:Name="btnManageCredentials" Header="Manage..."
                                          ToolTip="View and remove saved credentials"/>
                                <MenuItem x:Name="btnChangePassword" Header="Change Password..."
                                          ToolTip="Replace the password stored for a saved credential"/>
                                <Separator/>
                                <MenuItem x:Name="btnTestCredential" Header="Test Credential..."
                                          ToolTip="Check that a saved credential still authenticates, before a maintenance window finds out the hard way"/>
                            </ContextMenu>
                        </Button.ContextMenu>
                    </Button>
                </StackPanel>
            </Grid>
        </Border>

        <!-- Toolbar: one row per job - the server list, how a run behaves, and
             the runs themselves - so nothing is pushed off a small screen.
             Rows 2 and 3 wrap rather than clip if the window is narrower still. -->
        <Border Grid.Row="1" Background="#181825" CornerRadius="6" Padding="10,6" Margin="0,0,0,10">
            <StackPanel>

                <!-- Row 1: server list -->
                <Grid>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBox Grid.Column="0" x:Name="txtServerName" MinWidth="180" Margin="3"
                             VerticalContentAlignment="Center"
                             ToolTip="Enter server name(s) separated by commas, or an AD search filter"/>
                    <StackPanel Grid.Column="1" Orientation="Horizontal">
                        <Button x:Name="btnAddServer" Content="Add Server(s)" Style="{StaticResource AccentButton}"/>
                        <Button x:Name="btnBrowseAD" Content="Browse AD" ToolTip="Import servers from Active Directory OU"/>
                        <Button x:Name="btnImportFile" Content="Import CSV" ToolTip="Import server list from text/CSV file"/>
                        <Border Width="1" Background="#45475a" Margin="8,2"/>
                        <Button x:Name="btnRemoveSelected" Content="Remove Selected"/>
                        <Button x:Name="btnClearAll" Content="Clear All"/>
                    </StackPanel>
                    <StackPanel Grid.Column="2" Orientation="Horizontal">
                        <Border Width="1" Background="#45475a" Margin="8,2"/>
                        <Button x:Name="btnExportCSV" Content="Export" ToolTip="Export results to CSV"/>
                    </StackPanel>
                </Grid>

                <Border Height="1" Background="#313244" Margin="0,6"/>

                <!-- Row 2: run settings -->
                <WrapPanel Orientation="Horizontal">
                    <TextBlock Text="Mode:" Foreground="#a6adc8" VerticalAlignment="Center"
                               Margin="4,0,4,0" FontSize="12"/>
                    <Border Background="#313244" CornerRadius="4" Padding="2" VerticalAlignment="Center">
                        <StackPanel Orientation="Horizontal">
                            <RadioButton x:Name="rbParallel" Content="Parallel" IsChecked="True"
                                         Foreground="#cdd6f4" Margin="6,2,8,2" FontSize="12"
                                         VerticalContentAlignment="Center"
                                         ToolTip="Update all selected servers at the same time"/>
                            <RadioButton x:Name="rbSequential" Content="Sequential"
                                         Foreground="#cdd6f4" Margin="4,2,6,2" FontSize="12"
                                         VerticalContentAlignment="Center"
                                         ToolTip="Update servers one-by-one, waiting for each to finish before starting the next"/>
                        </StackPanel>
                    </Border>
                    <TextBlock Text="Max parallel:" Foreground="#a6adc8" VerticalAlignment="Center"
                               Margin="10,0,4,0" FontSize="12"/>
                    <ComboBox x:Name="cboParallel" Width="58" VerticalAlignment="Center"
                              SelectedIndex="3"
                              ToolTip="How many servers may be worked on at the same time in Parallel mode">
                        <ComboBoxItem Content="1"/>
                        <ComboBoxItem Content="2"/>
                        <ComboBoxItem Content="5"/>
                        <ComboBoxItem Content="10"/>
                        <ComboBoxItem Content="15"/>
                        <ComboBoxItem Content="20"/>
                        <ComboBoxItem Content="30"/>
                    </ComboBox>
                    <TextBlock Text="Limit:" Foreground="#a6adc8" VerticalAlignment="Center"
                               Margin="10,0,4,0" FontSize="12"
                               ToolTip="Time limit for a single install"/>
                    <ComboBox x:Name="cboInstallTimeout" Width="72" VerticalAlignment="Center"
                              SelectedIndex="2"
                              ToolTip="How long to wait for an install before giving up on watching it. A cumulative update often needs more than an hour. Running out of time does not cancel anything: the install carries on and the server is marked 'Still installing'.">
                        <ComboBoxItem Content="30 min"/>
                        <ComboBoxItem Content="60 min"/>
                        <ComboBoxItem Content="90 min"/>
                        <ComboBoxItem Content="120 min"/>
                        <ComboBoxItem Content="180 min"/>
                        <ComboBoxItem Content="240 min"/>
                    </ComboBox>
                    <TextBlock Text="Reboot:" Foreground="#a6adc8" VerticalAlignment="Center"
                               Margin="10,0,4,0" FontSize="12"
                               ToolTip="How long to watch for a server to come back"/>
                    <ComboBox x:Name="cboRebootTimeout" Width="72" VerticalAlignment="Center"
                              SelectedIndex="1"
                              ToolTip="How long to watch for a server to come back after a reboot. A server that applies a cumulative update while booting can take far longer than the default. Running out of time does not cancel anything - the server is simply no longer watched.">
                        <ComboBoxItem Content="15 min"/>
                        <ComboBoxItem Content="30 min"/>
                        <ComboBoxItem Content="45 min"/>
                        <ComboBoxItem Content="60 min"/>
                        <ComboBoxItem Content="90 min"/>
                        <ComboBoxItem Content="120 min"/>
                    </ComboBox>
                    <Button x:Name="btnHeldBackKB" Content="Held-back KBs" FontSize="12" Margin="10,0,0,0"
                            ToolTip="Updates to skip on every install - for a cumulative that is known to fail here, or one waiting on a vendor fix"/>
                    <Button x:Name="btnEmail" Content="Email..." FontSize="12" Margin="6,0,0,0"
                            ToolTip="Send the result of a run by email, so a night window does not have to be read off this screen"/>
                </WrapPanel>

                <Border Height="1" Background="#313244" Margin="0,6"/>

                <!-- Row 3: runs. Stop stays pinned to the right edge where it is
                     easy to find in a hurry. -->
                <DockPanel LastChildFill="True">
                    <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
                        <Border Width="1" Background="#45475a" Margin="8,2"/>
                        <Button x:Name="btnStop" Content="Stop" Style="{StaticResource DangerButton}"
                                IsEnabled="False"
                                ToolTip="Stop queued work and stop monitoring. Work already sent to a server cannot be recalled."/>
                    </StackPanel>
                    <WrapPanel Orientation="Horizontal">
                        <Button x:Name="btnScanSelected" Content="Scan Selected" Style="{StaticResource AccentButton}"
                                ToolTip="Check for updates on checked servers only"/>
                        <Button x:Name="btnInstallSelected" Content="Install Selected" Style="{StaticResource SuccessButton}"
                                ToolTip="Install updates on checked servers only"/>
                        <Button x:Name="btnRebootSelected" Content="Reboot Selected" Style="{StaticResource DangerButton}"
                                ToolTip="Reboot checked servers that require it"/>
                        <Border Width="1" Background="#45475a" Margin="8,2"/>
                        <Button x:Name="btnScanAll" Content="Scan All" Style="{StaticResource AccentButton}"
                                ToolTip="Check for available updates on ALL servers"/>
                        <Button x:Name="btnInstallAll" Content="Install All" Style="{StaticResource SuccessButton}"
                                ToolTip="Install available updates on ALL servers"/>
                        <Button x:Name="btnRebootAll" Content="Reboot All" Style="{StaticResource DangerButton}"
                                ToolTip="Reboot ALL servers that require it"/>
                        <Border Width="1" Background="#45475a" Margin="8,2"/>
                        <Button x:Name="btnPatchWindow" Content="Patch Window..."
                                ToolTip="Scan and install now, then reboot one by one at a time you choose - the tool stays open until then; a locked screen is fine"/>
                    </WrapPanel>
                </DockPanel>
            </StackPanel>
        </Border>

        <!-- Server Grid -->
        <DataGrid Grid.Row="2" x:Name="dgServers"
                  AutoGenerateColumns="False"
                  CanUserAddRows="False"
                  CanUserDeleteRows="False"
                  IsReadOnly="False"
                  SelectionUnit="FullRow"
                  Margin="0,0,0,10">
            <DataGrid.Columns>
                <DataGridCheckBoxColumn Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}"
                                        Header="" Width="30" IsReadOnly="False"/>
                <DataGridTextColumn Binding="{Binding ServerName}" Header="Server" Width="160" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding CredentialLabel}" Header="Credential" Width="150" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding Status}" Header="Status" Width="120" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding Available}" Header="Available" Width="80" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding Installed}" Header="Installed" Width="80" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding RebootRequired}" Header="Reboot?" Width="80" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding LastScan}" Header="Last Scan" Width="150" IsReadOnly="True"/>
                <DataGridTextColumn Binding="{Binding Details}" Header="Details" Width="*" IsReadOnly="True"/>
            </DataGrid.Columns>

            <DataGrid.ContextMenu>
                <ContextMenu>
                    <MenuItem x:Name="ctxScan" Header="Scan for Updates"/>
                    <MenuItem x:Name="ctxInstall" Header="Install Updates"/>
                    <MenuItem x:Name="ctxReboot" Header="Reboot Server"/>
                    <Separator/>
                    <MenuItem x:Name="ctxViewUpdates" Header="View Available Updates"/>
                    <Separator/>
                    <MenuItem x:Name="ctxAssignCredential" Header="Assign Credential"/>
                    <Separator/>
                    <MenuItem x:Name="ctxSelectAll" Header="Select All"/>
                    <MenuItem x:Name="ctxDeselectAll" Header="Deselect All"/>
                    <Separator/>
                    <MenuItem x:Name="ctxRemove" Header="Remove from List"/>
                </ContextMenu>
            </DataGrid.ContextMenu>
        </DataGrid>

        <!-- Status bar -->
        <Border Grid.Row="3" Margin="0,0,0,6">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0" Orientation="Horizontal">
                    <TextBlock x:Name="txtStatusBar" Text="Ready" Foreground="#a6adc8" FontSize="12"
                               VerticalAlignment="Center"/>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal">
                    <!-- Shown only while a patch window is scheduled or running. -->
                    <StackPanel x:Name="pnlPatchWindow" Orientation="Horizontal" Visibility="Collapsed"
                                Margin="0,0,16,0">
                        <TextBlock x:Name="txtPatchWindow" Foreground="#f9e2af" FontSize="12"
                                   VerticalAlignment="Center"/>
                        <Button x:Name="btnCancelPatchWindow" Content="Cancel" FontSize="11"
                                Padding="8,1" Margin="8,0,0,0"
                                ToolTip="Cancel the scheduled patch window. Work already started is not recalled."/>
                    </StackPanel>
                    <TextBlock x:Name="txtServerCount" Text="0 servers" Foreground="#a6adc8"
                               FontSize="12" VerticalAlignment="Center" Margin="0,0,16,0"/>
                    <ProgressBar x:Name="progressBar" Width="200" Height="8"
                                 Background="#313244" Foreground="#89b4fa"
                                 BorderThickness="0" Visibility="Collapsed"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- Log panel -->
        <Border Grid.Row="4" Background="#181825" CornerRadius="6" Padding="2">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <Grid Grid.Row="0" Margin="8,4">
                    <TextBlock Text="Activity Log" FontSize="12" FontWeight="SemiBold"
                               Foreground="#a6adc8" VerticalAlignment="Center"/>
                    <Button x:Name="btnClearLog" Content="Clear" HorizontalAlignment="Right"
                            FontSize="11" Padding="8,2"/>
                </Grid>
                <TextBox Grid.Row="1" x:Name="txtLog"
                         IsReadOnly="True" TextWrapping="Wrap"
                         VerticalScrollBarVisibility="Auto"
                         Background="#11111b" Foreground="#a6adc8"
                         BorderThickness="0" FontFamily="Consolas" FontSize="12"
                         Margin="4,0,4,4"/>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

# -- Create Window -------------------------------------------------------------
$reader = [System.Xml.XmlNodeReader]::new($xaml)
$window = [Windows.Markup.XamlReader]::Load($reader)

# -- Resolve named controls ---------------------------------------------------
$ui = @{}
$xaml.SelectNodes('//*[@*[contains(translate(name(),"x","X"),"Name")]]') | ForEach-Object {
    $name = $_.Name
    if (-not $name) { $name = $_.'x:Name' }
    if ($name) { $ui[$name] = $window.FindName($name) }
}

# -- State ---------------------------------------------------------------------
$script:Credentials  = @{}   # Key = "DOMAIN\user" (label), Value = PSCredential object
$script:DefaultCredentialLabel = $null  # label of the default/first credential added
$script:ServerData   = [System.Collections.ObjectModel.ObservableCollection[PSObject]]::new()
$script:RunspacePool = $null
$script:ActiveJobs   = [System.Collections.Generic.List[PSObject]]::new()

$ui.dgServers.ItemsSource = $script:ServerData

# -- Sequential queue state ----------------------------------------------------
$script:SequentialQueue = [System.Collections.Generic.Queue[string]]::new()
$script:SequentialRunning = $false

# -- Persistent Storage --------------------------------------------------------
# Set whenever a row changes; the job timer then writes the list out. Saving
# only on exit meant a workstation that crashed at night came back with a grid
# from before the evening's scans and installs, and a restored patch window
# went by that.
$script:ListChanged = $false
$script:SaveProblem = ""

function Save-ServerList {
    # Scan results are persisted too, so a restart no longer wipes the picture
    # of the estate. LastScan travels with them, which is what tells the user
    # how stale the numbers are.
    $data = @($script:ServerData | ForEach-Object {
        @{
            Name           = $_.ServerName
            Credential     = $_.CredentialLabel
            Selected       = [bool]$_.Selected
            Status         = $_.Status
            Available      = $_.Available
            Installed      = $_.Installed
            RebootRequired = $_.RebootRequired
            LastScan       = $_.LastScan
            Details        = $_.Details
            UpdateList     = $_.UpdateList
            InstallIssue   = $_.InstallIssue
        }
    })
    # Cleared first: a list that cannot be written is tried again at the next
    # change, not twice a second.
    $script:ListChanged = $false
    try {
        # -InputObject, not a pipeline: an empty list sends nothing down a
        # pipeline, so the file kept the servers that had just been removed.
        # Written aside and swapped in, because this now happens in the middle
        # of runs, and a crash half way must not cost the whole list.
        $temp = "$($script:DataFile).tmp"
        ConvertTo-Json -InputObject $data -Depth 5 |
            Set-Content -LiteralPath $temp -Encoding UTF8 -Force -ErrorAction Stop
        if (Test-Path -LiteralPath $script:DataFile) {
            [System.IO.File]::Replace($temp, $script:DataFile, [NullString]::Value)
        } else {
            Move-Item -LiteralPath $temp -Destination $script:DataFile -ErrorAction Stop
        }
        $script:SaveProblem = ""
    } catch {
        # Said once, not at every change.
        if ($script:SaveProblem -ne $_.Exception.Message) {
            $script:SaveProblem = $_.Exception.Message
            Write-Log "Could not save the server list: $($script:SaveProblem)" "WARN"
        }
    }
}

function Load-ServerList {
    if (Test-Path $script:DataFile) {
        try {
            $raw = Get-Content $script:DataFile -Raw | ConvertFrom-Json
            foreach ($item in $raw) {
                # Support both old format (plain strings) and new format (objects with Name/Credential)
                $name = $null
                $credLabel = ""
                if ($item -is [string]) {
                    $name = $item
                } elseif ($item.Name) {
                    $name = $item.Name
                    $credLabel = if ($item.Credential) { $item.Credential } else { "" }
                }
                if ($name -and -not ($script:ServerData | Where-Object { $_.ServerName -eq $name })) {
                    $entry = New-ServerEntry -Name $name -CredLabel $credLabel

                    if ($item -isnot [string]) {
                        if ($null -ne $item.Selected)  { $entry.Selected       = [bool]$item.Selected }
                        if ($item.Status)              { $entry.Status         = $item.Status }
                        if ($item.Available)           { $entry.Available      = $item.Available }
                        if ($item.Installed)           { $entry.Installed      = $item.Installed }
                        if ($item.RebootRequired)      { $entry.RebootRequired = $item.RebootRequired }
                        if ($item.LastScan)            { $entry.LastScan       = $item.LastScan }
                        if ($item.Details)             { $entry.Details        = $item.Details }
                        if ($item.UpdateList)          { $entry.UpdateList     = @($item.UpdateList) }
                        if ($item.InstallIssue)        { $entry.InstallIssue   = [string]$item.InstallIssue }

                        # A status like "Installing..." only means something
                        # while a job is behind it. After a restart there is
                        # none, so say the operation was interrupted rather
                        # than imply work is still in flight.
                        # An install is the exception: it runs on without the
                        # tool, so the server is not free to be rebooted.
                        if ($entry.Status -like "Installing*") {
                            $entry.Details = "Tool was closed during the install, which may still be running on the server. Rescan to get the current state."
                            $entry.Status  = "Still installing"
                        } elseif ($entry.Status -like "Scanning*" -or
                            $entry.Status -like "Checking*" -or
                            $entry.Status -like "Rebooting*") {
                            $entry.Details = "Tool was closed during '$($entry.Status)'. Rescan to get the current state."
                            $entry.Status  = "Interrupted"
                        }
                    }

                    $script:ServerData.Add($entry)
                }
            }
            Write-Log "Loaded $(@($raw).Count) server(s) from saved list"
        } catch {
            # The next save would replace it with whatever was read so far.
            $kept = "$($script:DataFile).unreadable"
            Copy-Item -LiteralPath $script:DataFile -Destination $kept -Force -ErrorAction SilentlyContinue
            Write-Log "Failed to load saved server list: $($_.Exception.Message). A copy of the file was kept as $kept" "WARN"
        }
    }
    Update-ServerCount
}

# -- Helpers -------------------------------------------------------------------
function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $now = Get-Date
    $window.Dispatcher.Invoke([action]{
        $ui.txtLog.AppendText("[$($now.ToString('HH:mm:ss'))] $Level  $Message`r`n")
        $ui.txtLog.ScrollToEnd()
    })
    # Persist to disk as well, so the run leaves an audit trail. A failure to
    # write must never take down the UI, hence the swallow.
    try {
        Add-Content -Path $script:LogFile -Encoding UTF8 -ErrorAction Stop `
            -Value ("{0} {1,-5} {2}" -f $now.ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message)
    } catch { }
}

function Update-StatusBar {
    param([string]$Text)
    $window.Dispatcher.Invoke([action]{
        $ui.txtStatusBar.Text = $Text
    })
}

function Update-ServerCount {
    $window.Dispatcher.Invoke([action]{
        $count = $script:ServerData.Count
        $ui.txtServerCount.Text = "$count server$(if($count -ne 1){'s'})"
    })
}

function Show-Progress {
    param([bool]$Visible, [int]$Value = 0, [int]$Max = 100)
    $window.Dispatcher.Invoke([action]{
        $ui.progressBar.Visibility = if ($Visible) { "Visible" } else { "Collapsed" }
        $ui.progressBar.Maximum = $Max
        $ui.progressBar.Value = $Value
    })
}

# Progress is tracked per batch. Show-Progress on its own was only ever called
# with -Value 0, so the bar stayed empty for the entire run.
$script:ProgressTotal = 0
$script:ProgressDone  = 0

function Start-ProgressBatch {
    param([int]$Total)
    $script:ProgressTotal = $Total
    $script:ProgressDone  = 0
    Show-Progress -Visible $true -Value 0 -Max $Total
}

function Step-Progress {
    # Ad-hoc single operations (context menu, post-reboot rescan) run outside a
    # batch and must not push the bar past its maximum.
    if ($script:ProgressTotal -le 0) { return }
    $script:ProgressDone++
    Show-Progress -Visible $true -Max $script:ProgressTotal `
                  -Value ([Math]::Min($script:ProgressDone, $script:ProgressTotal))
    if ($script:ProgressDone -ge $script:ProgressTotal) { $script:ProgressTotal = 0 }
}

function New-ServerEntry {
    param([string]$Name, [string]$CredLabel = "")
    $label = $CredLabel
    if (-not $label -and $script:DefaultCredentialLabel) {
        $label = $script:DefaultCredentialLabel
    }
    [PSCustomObject]@{
        Selected        = $true
        ServerName      = $Name.Trim().ToUpper()
        CredentialLabel = $label
        Status          = "Added"
        Available       = "-"
        Installed       = "-"
        RebootRequired  = "-"
        LastScan        = "-"
        Details         = ""
        UpdateList      = @()
        # What went wrong in the last install, or "". Kept apart from Status and
        # Details because the confirming scan rewrites both of those.
        InstallIssue    = ""
    }
}

function Get-StatusColor {
    param([string]$Status)
    switch -Wildcard ($Status) {
        "Up to date"       { "#a6e3a1" }  # green
        "Back Online"      { "#a6e3a1" }  # green
        "Available*"       { "#f9e2af" }  # yellow
        "Installing*"      { "#89b4fa" }  # blue
        "Rebooting*"       { "#cba6f7" }  # purple
        "Reboot Req*"      { "#fab387" }  # peach
        "Scanning*"        { "#89dceb" }  # sky
        "Error*"           { "#f38ba8" }  # red
        "Offline"          { "#6c7086" }  # grey
        "Partially Online" { "#fab387" }  # peach
        default            { "#cdd6f4" }  # text
    }
}

# -- Saved credentials (DPAPI) ------------------------------------------------
# ConvertFrom-SecureString protects the password with DPAPI under the current
# user, so the stored blob is worthless to any other Windows account and on any
# other machine. It is NOT protection against this account: anything running as
# this user on this PC can decrypt it, which is why saving is opt-in.
function Save-Credentials {
    if (-not $ui.chkRememberCredentials.IsChecked) { return }
    try {
        # Nothing left to remember means the file has to go, not be rewritten
        # empty: piping an empty array into ConvertTo-Json produces no output
        # at all, so Set-Content left the previous contents untouched and the
        # last credential removed reappeared on the next launch.
        if ($script:Credentials.Count -eq 0) {
            Remove-SavedCredentials
            return
        }
        if (-not (Test-Path -LiteralPath $script:CredDir)) {
            New-Item -ItemType Directory -Path $script:CredDir -Force | Out-Null
        }
        $data = @(foreach ($label in @($script:Credentials.Keys)) {
            $c = $script:Credentials[$label]
            @{
                UserName  = $c.UserName
                Password  = ($c.Password | ConvertFrom-SecureString)
                IsDefault = ($label -eq $script:DefaultCredentialLabel)
            }
        })
        $data | ConvertTo-Json -Depth 3 | Set-Content -Path $script:CredFile -Encoding UTF8 -Force
    } catch {
        Write-Log "Could not save credentials: $($_.Exception.Message)" "WARN"
    }
}

function Load-Credentials {
    if (-not (Test-Path -LiteralPath $script:CredFile)) { return $false }
    try {
        $raw = Get-Content -LiteralPath $script:CredFile -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($item in @($raw)) {
            if (-not $item.UserName -or -not $item.Password) { continue }
            $sec  = ConvertTo-SecureString $item.Password -ErrorAction Stop
            $cred = New-Object System.Management.Automation.PSCredential($item.UserName, $sec)
            $script:Credentials[$item.UserName] = $cred
            if ($item.IsDefault -or -not $script:DefaultCredentialLabel) {
                $script:DefaultCredentialLabel = $item.UserName
            }
        }
    } catch {
        # Normally means the file was written by a different Windows account or
        # copied from another machine, so DPAPI refuses to unprotect it.
        Write-Log "Saved credentials could not be decrypted - please re-enter them" "WARN"
        $script:Credentials.Clear()
        $script:DefaultCredentialLabel = $null
        Remove-SavedCredentials
        return $false
    }
    if ($script:Credentials.Count -gt 0) {
        Update-CredentialStatus
        Write-Log "Restored $($script:Credentials.Count) saved credential(s)"
        return $true
    }
    return $false
}

function Remove-SavedCredentials {
    if (Test-Path -LiteralPath $script:CredFile) {
        Remove-Item -LiteralPath $script:CredFile -Force -ErrorAction SilentlyContinue
    }
}

# Reloads the window log from today's file. Must run before this session writes
# anything, otherwise the session's own lines get read back and duplicated.
function Restore-LogWindow {
    param([int]$MaxLines = 200)
    if (-not (Test-Path -LiteralPath $script:LogFile)) { return }
    try {
        $lines = @(Get-Content -LiteralPath $script:LogFile -Encoding UTF8 -ErrorAction Stop)
        if ($lines.Count -eq 0) { return }
        $tail = if ($lines.Count -gt $MaxLines) { $lines[(-$MaxLines)..-1] } else { $lines }
        $ui.txtLog.AppendText(($tail -join "`r`n") + "`r`n")
        $ui.txtLog.AppendText("----- above restored from $($script:LogFile) -----`r`n")
        $ui.txtLog.ScrollToEnd()
    } catch { }
}

function Add-CredentialSet {
    param([string]$Message = "Enter credentials (domain\username)")
    $cred = Get-Credential -Message $Message
    if ($cred) {
        $label = $cred.UserName
        $script:Credentials[$label] = $cred
        # First credential becomes the default
        if (-not $script:DefaultCredentialLabel) {
            $script:DefaultCredentialLabel = $label
            # Assign to any servers that have no credential yet
            foreach ($s in $script:ServerData) {
                if (-not $s.CredentialLabel) {
                    $s.CredentialLabel = $label
                }
            }
            $ui.dgServers.Items.Refresh()
        }
        Update-CredentialStatus
        Save-Credentials
        Write-Log "Added credential: $label"
        return $label
    }
    return $null
}

# Removes a credential set and re-points whatever referred to it. Kept out of
# the Manage button's handler so it can be exercised without opening a dialog.
function Remove-CredentialSet {
    param([string]$Label)

    if (-not $Label -or -not $script:Credentials.ContainsKey($Label)) { return $false }
    $script:Credentials.Remove($Label)

    # Pick the replacement default BEFORE re-pointing the servers. The other
    # order handed them $DefaultCredentialLabel while it still held the label
    # being deleted, so they kept a reference to a credential that no longer
    # existed and Get-ServerCredential quietly fell back to whichever one
    # happened to be first - possibly an account for another domain, which
    # costs a failed logon on every one of those servers.
    if ($script:DefaultCredentialLabel -eq $Label) {
        $script:DefaultCredentialLabel =
            if ($script:Credentials.Count -gt 0) { @($script:Credentials.Keys)[0] } else { $null }
    }
    $replacement = if ($script:DefaultCredentialLabel) { $script:DefaultCredentialLabel } else { "" }
    foreach ($s in $script:ServerData) {
        if ($s.CredentialLabel -eq $Label) {
            $s.CredentialLabel = $replacement
        }
    }

    $ui.dgServers.Items.Refresh()
    Update-CredentialStatus
    # Without this the removal lived only in memory: credentials.json still
    # held the account, so the next launch loaded it straight back and the
    # deletion looked like it had never happened. Save-Credentials writes the
    # whole set, so rewriting it here is all that is needed.
    Save-Credentials
    Save-ServerList
    Write-Log "Removed credential: $Label"
    return $true
}

# The credential picker shared by Change Password and Test. One entry needs no
# question at all; several use the numbered prompt the Assign Credential dialog
# already uses, so every credential action reads the same way.
function Select-CredentialLabel {
    param([string]$Title, [string]$Prompt)

    if ($script:Credentials.Count -eq 0) {
        [System.Windows.MessageBox]::Show("No credentials added yet.", $Title, "OK", "Information") | Out-Null
        return $null
    }

    $credList = @($script:Credentials.Keys)
    if ($credList.Count -eq 1) { return $credList[0] }

    $options = for ($i = 0; $i -lt $credList.Count; $i++) { "$($i+1). $($credList[$i])" }
    $msg = "$Prompt`n`n$($options -join "`n")`n`nEnter the number:"
    try {
        $choice = [Microsoft.VisualBasic.Interaction]::InputBox($msg, $Title, "1")
    } catch {
        $choice = ""
    }
    if (-not $choice) { return $null }

    $idx = 0
    if ([int]::TryParse($choice, [ref]$idx) -and $idx -ge 1 -and $idx -le $credList.Count) {
        return $credList[$idx - 1]
    }
    [System.Windows.MessageBox]::Show("That is not one of the listed numbers.", $Title, "OK", "Warning") | Out-Null
    return $null
}

# Replaces the password on an existing credential set. The label is deliberately
# left alone: it is the key every server entry stores, so changing it here would
# strand each of them on an account that no longer exists. Kept out of the
# button's handler so it can be exercised without opening a dialog.
function Set-CredentialPassword {
    param(
        [string]$Label,
        [System.Security.SecureString]$Password
    )

    if (-not $Label -or -not $script:Credentials.ContainsKey($Label)) { return $false }
    # An empty password would be stored and then fail every logon with nothing
    # in the log to explain it, so refuse it instead of writing it out.
    if (-not $Password -or $Password.Length -eq 0) { return $false }

    # PSCredential.Password is read-only, so the set is replaced rather than
    # edited in place. The label is reused as the username on purpose.
    $script:Credentials[$Label] =
        New-Object System.Management.Automation.PSCredential($Label, $Password)

    # Same reason as Remove-CredentialSet: without this the new password lives
    # only in memory and the next launch reads the old one back off disk.
    Save-Credentials
    Write-Log "Changed password for credential: $Label"
    return $true
}

function Update-CredentialStatus {
    $window.Dispatcher.Invoke([action]{
        $count = $script:Credentials.Count
        if ($count -eq 0) {
            $ui.txtCredentialStatus.Text = "No credentials"
            $ui.txtCredentialStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFrom("#f38ba8")
        } elseif ($count -eq 1) {
            $label = @($script:Credentials.Keys)[0]
            $ui.txtCredentialStatus.Text = "Credential: $label"
            $ui.txtCredentialStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFrom("#a6e3a1")
        } else {
            $ui.txtCredentialStatus.Text = "$count credential sets"
            $ui.txtCredentialStatus.Foreground = [Windows.Media.BrushConverter]::new().ConvertFrom("#a6e3a1")
        }
    })
}

function Get-ServerCredential {
    param([string]$ServerName)
    $entry = $script:ServerData | Where-Object { $_.ServerName -eq $ServerName } | Select-Object -First 1
    $label = $null
    if ($entry -and $entry.CredentialLabel) {
        $label = $entry.CredentialLabel
    }
    if (-not $label) { $label = $script:DefaultCredentialLabel }
    if ($label -and $script:Credentials.ContainsKey($label)) {
        return $script:Credentials[$label]
    }
    # Fallback: the entry may still point at a credential that has been removed.
    # Using a different one is a guess - and a wrong guess costs a failed logon
    # against the server - so it is recorded rather than done silently.
    if ($script:Credentials.Count -gt 0) {
        $fallback = @($script:Credentials.Keys)[0]
        if ($label) {
            Write-Log "$ServerName : credential '$label' no longer exists, falling back to '$fallback'" "WARN"
        }
        return $script:Credentials[$fallback]
    }
    return $null
}

function Ensure-Credential {
    if ($script:Credentials.Count -eq 0) {
        $result = Add-CredentialSet -Message "Enter credentials for server management (domain\username)"
        return ($null -ne $result)
    }
    return $true
}

# -- Stale-password guard -----------------------------------------------------
# A password rotated in the domain but not here is fired at every server in the
# batch at once, and each rejection is a bad logon against the same account. A
# fifty-server scan therefore walks straight into the domain lockout policy and
# locks the very account the maintenance window depends on. So an account is
# tried on a server or two first, the rest wait for the answer, and rejections
# stop the run before the policy does.
$script:AuthFailureLimit  = 2      # rejections tolerated before the run is halted
$script:LogonTrustMinutes = 15     # how long an accepted logon vouches for the next
$script:LogonStates       = @{}
$script:AuthHaltPending  = $false
$script:AuthHaltReason   = ""

# "The server said no to this account", as opposed to "the server could not be
# reached". Only the first kind is worth stopping a run over: an unreachable
# server costs nothing but itself, while a rejected logon spends part of a
# lockout budget shared with every other server in the batch.
function Test-AuthFailure {
    param([string]$ErrorText)
    if (-not $ErrorText) { return $false }
    return [bool]($ErrorText -match 'access is denied|access denied|logon failure|user name or password|username or password|password has expired|account has expired|locked out|no logon servers|0x8007052e|0x80070005|0x80070775|0x80070532|0x80070533')
}

# Being told the account is already locked is not a count-towards-the-limit
# event. The damage is done, and every further attempt only extends the lockout
# window, so this stops the run on its own.
function Test-AccountLockedOut {
    param([string]$ErrorText)
    if (-not $ErrorText) { return $false }
    return [bool]($ErrorText -match 'locked out|0x80070775')
}

# What is known about one account. Kept per account: a success of one says
# nothing about the password of another. A changed password is a new credential
# object, and starts from nothing.
function Get-LogonState {
    param($Credential)
    if (-not $Credential) { return $null }
    $key   = $Credential.UserName.ToLowerInvariant()
    $state = $script:LogonStates[$key]
    if (-not $state -or -not [object]::ReferenceEquals($state.Credential, $Credential)) {
        $state = [PSCustomObject]@{
            Credential = $Credential
            Failures   = 0
            AcceptedAt = $null
            Probing    = 0
            Held       = [System.Collections.Generic.List[PSObject]]::new()
        }
        $script:LogonStates[$key] = $state
    }
    return $state
}

function Test-LogonAccepted {
    param($State)
    return [bool]($State.AcceptedAt -and
        ((Get-Date) - $State.AcceptedAt).TotalMinutes -lt $script:LogonTrustMinutes)
}

# Moves the jobs waiting for an account: all of them once it has been accepted,
# otherwise only as many logon checks as may still be rejected. The check is a
# logon and nothing more, so nobody waits for a whole scan to learn the answer.
function Step-LogonGate {
    param($State)

    if (Test-LogonAccepted -State $State) {
        foreach ($job in @($State.Held)) {
            $State.Held.Remove($job) | Out-Null
            $job.HeldFor = ""
            $job.Handle  = $job.PowerShell.BeginInvoke()
        }
        return
    }
    if ($script:AuthHaltPending) { return }

    foreach ($job in @($State.Held | Where-Object { -not $_.Probed })) {
        if ($State.Failures + $State.Probing -ge $script:AuthFailureLimit) { return }
        $job.Probed = $true
        $State.Probing++
        if ($State.Held.Count -gt 1) {
            Write-Log "$($job.HeldFor) : checking that '$($State.Credential.UserName)' is accepted, other servers wait for the answer"
        }
        Start-AsyncJob -ScriptBlock $script:CredentialTestScript -Arguments @($job.HeldFor, $State.Credential) `
                       -State $State -Gate -OnComplete {
            param($result)
            Complete-LogonProbe -State $State -Job $job -Result ($result | Select-Object -First 1)
        }.GetNewClosure()
    }
}

# A server that failed the check gets that error as the result of its job. The
# job itself is not run: it would only spend one more logon to say the same.
function Complete-LogonProbe {
    param($State, $Job, $Result)

    $State.Probing--
    try {
        if (-not ($Result -and $Result.Success)) {
            $State.Held.Remove($Job) | Out-Null
            $script:ActiveJobs.Remove($Job) | Out-Null
            $Job.PowerShell.Dispose()
            $why = if ($Result -and $Result.Error) { $Result.Error } else { "the logon check returned nothing" }
            if ($Job.OnComplete) {
                & $Job.OnComplete ([PSCustomObject]@{
                    Success        = $false
                    Updates        = @()
                    Count          = 0
                    InstalledCount = 0
                    FailedCount    = 0
                    RebootRequired = $false
                    Error          = $why
                    Message        = "Logon check failed"
                })
            }
        }
    } finally {
        Step-LogonGate -State $State
    }
}

# Stop has dropped the jobs; what is known about the accounts stays.
function Clear-LogonGate {
    foreach ($state in @($script:LogonStates.Values)) {
        $state.Held.Clear()
        $state.Probing = 0
    }
}

# Reads the outcome of one finished job. Every operation returns the same
# Success/Error shape, so hooking this into the job timer covers scans,
# installs and reboots at once - and anything added later for free.
#
# Named rather than written into the tick itself for the usual reason: the
# tick's completion callbacks are closures, and a $script: counter updated
# inside one sets a copy that nobody ever reads.
function Register-JobAuthOutcome {
    # State: the account the job logged on with. Without one it was not a logon
    # to a server - a mail relay refusing a message must not stop a run.
    param($Result, $State, [switch]$Gate)

    if (-not $State) { return }
    $r = $Result | Select-Object -First 1
    if (-not $r) { return }
    if (-not ($r.PSObject.Properties.Name -contains 'Success')) { return }

    # A success is proof the password is good. Whatever was counted before was
    # about those servers rather than the account, so the budget goes back full.
    if ($r.Success) {
        $State.Failures   = 0
        $State.AcceptedAt = Get-Date
        return
    }

    if (-not (Test-AuthFailure -ErrorText $r.Error)) { return }
    $State.AcceptedAt = $null

    # A deliberate one-off probe from the Test button must not arm the guard:
    # the operator is watching that result, and a single logon is the whole
    # point of the check. The same check made ahead of a run does count.
    if ($r.Probe -and -not $Gate) { return }

    if (Test-AccountLockedOut -ErrorText $r.Error) {
        $script:AuthHaltPending = $true
        $script:AuthHaltReason  = "the account '$($State.Credential.UserName)' is already locked out"
        return
    }

    $State.Failures++
    if ($State.Failures -ge $script:AuthFailureLimit) {
        $script:AuthHaltPending = $true
        $script:AuthHaltReason  = "$($State.Failures) logons in a row as '$($State.Credential.UserName)' were rejected"
    }
}

# Split out so the tests can exercise the guard without a window, and so the one
# event that can cost a maintenance window cannot be missed in the log.
function Show-AuthHaltNotice {
    param([string]$Text, [string]$Title = "Logons are being rejected", [string]$Icon = "Warning")
    Show-Notice -Text $Text -Title $Title -Icon $Icon
}

# For anything a finished job has to tell the operator. The job timer does not
# tick again until its current tick returns, so a box opened from there and left
# on the screen overnight would hold back every reboot of a patch window. This
# way the tick returns first, and the timer goes on behind the box.
function Show-Notice {
    param([string]$Text, [string]$Title, [string]$Icon = "Information")
    $window.Dispatcher.BeginInvoke([action]{
        Open-NoticeBox -Text $Text -Title $Title -Icon $Icon
    }.GetNewClosure()) | Out-Null
}

function Open-NoticeBox {
    param([string]$Text, [string]$Title, [string]$Icon)
    [System.Windows.MessageBox]::Show($Text, $Title, "OK", $Icon) | Out-Null
}

# Runs once per tick, after every finished job has been handled, so the run is
# torn down between ticks rather than underneath a callback that is still
# running and about to start the next server.
function Step-AuthLockdown {
    if (-not $script:AuthHaltPending) { return $false }

    $reason = $script:AuthHaltReason
    # Re-arm straight away: the operator fixes the password and starts again,
    # and a guard that stayed tripped would be no guard at all.
    $script:AuthHaltPending = $false
    $script:AuthHaltReason  = ""

    Stop-AllOperations -Reason "Halted because $reason"
    $script:LogonStates.Clear()
    $text = "The run was stopped because $reason. " +
            "Every rejected logon spends part of the domain lockout budget for this account, " +
            "and the rest of the batch would have spent the remainder. " +
            "If the domain password was rotated, set the new one with Credentials > Change Password, " +
            "then confirm it with Test before starting again."
    Write-Log $text "ERROR"
    # The box waits for somebody to come and read it; the mail finds them.
    Send-Notification -Event 'Halt' -Summary "Run halted: $reason" -Lines @($text) | Out-Null
    Show-AuthHaltNotice -Text $text
    return $true
}

# -- Credential test ----------------------------------------------------------
# Deliberately goes over WinRM with the same credential the real work uses: a
# check that took a different route - an LDAP bind, say - could pass happily
# while every scan still failed.
$script:CredentialTestScript = {
    param([string]$ServerName, [PSCredential]$Credential)
    try {
        $name = Invoke-Command -ComputerName $ServerName -Credential $Credential -ErrorAction Stop `
            -ScriptBlock { $env:COMPUTERNAME }
        [PSCustomObject]@{ Success = $true;  Error = ""; RemoteName = "$name"; Probe = $true }
    } catch {
        [PSCustomObject]@{ Success = $false; Error = $_.Exception.Message; RemoteName = ""; Probe = $true }
    }
}

function Invoke-CredentialTest {
    param([string]$Label, [string]$ServerName)

    if (-not $Label -or -not $script:Credentials.ContainsKey($Label)) { return $false }
    if (-not $ServerName) { return $false }

    $cred = $script:Credentials[$Label]
    Write-Log "Testing credential '$Label' against $ServerName"
    Update-StatusBar "Testing credential against $ServerName..."

    Start-AsyncJob -ScriptBlock $script:CredentialTestScript -Arguments @($ServerName, $cred) `
                   -State (Get-LogonState -Credential $cred) -OnComplete {
        param($result)
        Complete-CredentialTest -Label $Label -ServerName $ServerName -Result $result
    }.GetNewClosure()
    return $true
}

# The verdict, and what to do about it. Telling the two apart is the whole value
# of the button: a rejected password and an unreachable server read almost the
# same in the log but need opposite responses.
function Complete-CredentialTest {
    param([string]$Label, [string]$ServerName, $Result)

    $r = $Result | Select-Object -First 1
    if ($r -and $r.Success) {
        Write-Log "Credential '$Label' authenticated against $ServerName (answered as $($r.RemoteName))"
        Update-StatusBar "Credential OK"
        Show-AuthHaltNotice -Title "Credential OK" -Icon "Information" `
            -Text "'$Label' authenticated against $ServerName. The server answered as $($r.RemoteName)."
        return $true
    }

    $err = if ($r -and $r.Error) { $r.Error } else { "no result came back from the test" }
    $hint = if (Test-AuthFailure -ErrorText $err) {
        "The server rejected the account. If the domain password was rotated, set the new one with Credentials > Change Password."
    } else {
        "This does not look like a password problem: the server could not be reached, or WinRM refused the connection."
    }

    Write-Log "Credential '$Label' failed against $ServerName - $err" "ERROR"
    Update-StatusBar "Credential test failed"
    Show-AuthHaltNotice -Title "Credential test failed" `
        -Text "'$Label' did not authenticate against $ServerName. $err $hint"
    return $false
}

# -- Initialize Runspace Pool -------------------------------------------------
# How many servers may be worked on at the same time. Was hardcoded to 10,
# which is too many for a thin link and too few for a large estate.
$script:RunspacePoolSize = 10

function Initialize-RunspacePool {
    param([int]$MaxThreads = 10)
    if ($script:RunspacePool) { $script:RunspacePool.Dispose() }
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $script:RunspacePool = [RunspaceFactory]::CreateRunspacePool(1, $MaxThreads, $iss, [System.Management.Automation.Host.PSHost]$Host)
    $script:RunspacePool.ApartmentState = "STA"
    $script:RunspacePool.Open()
    $script:RunspacePoolSize = $MaxThreads
}
Initialize-RunspacePool -MaxThreads $script:RunspacePoolSize

# Applies the "Max parallel" box. A pool cannot be resized while it still holds
# work, so this runs at the start of each batch rather than on selection change.
function Sync-RunspacePool {
    if (-not $ui.cboParallel.SelectedItem) { return }
    $desired = [int]$ui.cboParallel.SelectedItem.Content
    if ($desired -lt 1) { $desired = 1 }
    if ($desired -eq $script:RunspacePoolSize) { return }
    if ($script:ActiveJobs.Count -gt 0) {
        Write-Log "Max parallel stays at $($script:RunspacePoolSize) until the current operations finish" "WARN"
        return
    }
    Initialize-RunspacePool -MaxThreads $desired
    Write-Log "Max parallel set to $desired"
}

# -- Remote Operations ---------------------------------------------------------
# Uses scheduled-task approach: creates a temporary task that runs as SYSTEM on
# the remote server.  SYSTEM always has full access to the Windows Update Agent
# COM objects, which avoids the "Access denied" DCOM error that occurs when
# Invoke-Command runs under a delegated (network) token.

# Helper: the PowerShell code that will execute ON the remote server as SYSTEM
# for scanning.  It writes JSON results to a well-known temp file.
$script:ScanPayload = @'
# $LogPath and $ResultPath are supplied by the runner as a prelude, so every
# run writes to its own files and two operations against the same server
# cannot overwrite or delete each other's results.
function Log { param([string]$Msg) Add-Content -Path $LogPath -Value "$(Get-Date -Format 'HH:mm:ss') $Msg" -Force }

try {
    Log "Starting Windows Update scan"
    $updateSession = New-Object -ComObject Microsoft.Update.Session
    $searcher      = $updateSession.CreateUpdateSearcher()
    $searchResult  = $searcher.Search("IsInstalled=0 AND IsHidden=0")
    Log "Found $($searchResult.Updates.Count) update(s)"

    # Held-back updates are told apart, with the same test the install uses. An
    # install never takes them, so counting them as available left a server that
    # was as patched as it was meant to be "in need of attention" for good.
    if (-not $ExcludedKB) { $ExcludedKB = @() }
    $updates = @()
    $held    = @()
    foreach ($u in $searchResult.Updates) {
        $hit = @(@($u.KBArticleIDs) | Where-Object { $ExcludedKB -contains "$_" })
        if ($hit.Count -gt 0) {
            $held += "KB$($hit[0]): $($u.Title)"
            Log "Held back KB$($hit[0]): $($u.Title)"
            continue
        }
        $severity = "Unspecified"
        if ($u.MsrcSeverity) { $severity = $u.MsrcSeverity }
        $updates += @{
            Title    = $u.Title
            KB       = ($u.KBArticleIDs | Select-Object -First 1)
            Severity = $severity
            Size     = [math]::Round($u.MaxDownloadSize / 1MB, 1)
        }
    }

    # The update agent's own flag only covers what the agent installed. Updates
    # put on by hand - wusa, DISM, a vendor installer - leave the servicing
    # stack's keys set instead, and a server patched that way reported "no
    # reboot needed" while Windows was waiting for exactly that. Either source
    # counts, which is also what the install pre-flight looks at.
    $sysInfo        = New-Object -ComObject Microsoft.Update.SystemInfo
    $rebootRequired = [bool]$sysInfo.RebootRequired
    foreach ($key in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')) {
        if (Test-Path -LiteralPath $key) { $rebootRequired = $true }
    }

    $result = @{
        Success        = $true
        Updates        = $updates
        Count          = $updates.Count
        HeldBack       = $held
        RebootRequired = $rebootRequired
        Error          = $null
    }
    Log "Scan complete. Reboot required: $rebootRequired"
} catch {
    Log "EXCEPTION: $($_.Exception.Message)"
    $result = @{
        Success        = $false
        Updates        = @()
        Count          = 0
        RebootRequired = $false
        Error          = $_.Exception.Message
    }
}
# Whoever waits for this file reads it the moment it exists, so it may only
# appear under its real name once it is complete. Retried, because a virus
# scanner may hold a new file for a moment and the result exists nowhere else.
$result | ConvertTo-Json -Depth 5 | Set-Content -Path "$ResultPath.tmp" -Encoding UTF8 -Force
for ($try = 1; $try -le 10; $try++) {
    try {
        Move-Item -LiteralPath "$ResultPath.tmp" -Destination $ResultPath -Force -ErrorAction Stop
        break
    } catch {
        Log "Result file not in place yet: $($_.Exception.Message)"
        Start-Sleep -Seconds 1
    }
}
Log "Done"
'@

# Helper: PowerShell code for installing updates (runs as SYSTEM)
$script:InstallPayload = @'
# $LogPath and $ResultPath are supplied by the runner as a prelude - see the
# note on $script:ScanPayload above.
function Log { param([string]$Msg) Add-Content -Path $LogPath -Value "$(Get-Date -Format 'HH:mm:ss') $Msg" -Force }

try {
    Log "Starting Windows Update install process"
    $updateSession = New-Object -ComObject Microsoft.Update.Session
    $searcher      = $updateSession.CreateUpdateSearcher()
    Log "Searching for available updates..."
    $searchResult  = $searcher.Search("IsInstalled=0 AND IsHidden=0")
    Log "Found $($searchResult.Updates.Count) update(s)"

    # Updates the operator has chosen to hold back. $ExcludedKB arrives as a
    # plain assignment prepended by the caller; an empty list holds nothing back.
    if (-not $ExcludedKB) { $ExcludedKB = @() }
    $pending = @()
    $held    = @()
    foreach ($u in $searchResult.Updates) {
        $hit = @(@($u.KBArticleIDs) | Where-Object { $ExcludedKB -contains "$_" })
        if ($hit.Count -gt 0) {
            $held += "KB$($hit[0])"
            Log "Held back KB$($hit[0]) - on the exclusion list: $($u.Title)"
        } else {
            $pending += $u
        }
    }
    if ($held.Count -gt 0) {
        Log "Holding back $($held.Count) update(s): $($held -join ', ')"
    }

    if ($pending.Count -eq 0) {
        # "Nothing was pending" and "everything pending was held back" are
        # different answers, and only the first means the server is up to date.
        $noneMsg = if ($held.Count -gt 0) {
            "All $($held.Count) available update(s) are on the held-back list"
        } else {
            "No updates to install"
        }
        $result = @{
            Success        = $true
            InstalledCount = 0
            FailedCount    = 0
            RebootRequired = $false
            Error          = $null
            HeldBack       = $held
            Message        = $noneMsg
        }
    } else {
        # Accept EULAs - required before download/install
        foreach ($u in $pending) {
            if (-not $u.EulaAccepted) {
                $u.AcceptEula()
                Log "Accepted EULA: $($u.Title)"
            }
        }

        # ResultCode only ever says "Failed". The HRESULT next to it is what
        # says why, and the update agent already has it - without it the
        # operator is sent to the CBS log for something that was known here.
        $hints = @{
            '0x80070070' = 'not enough disk space'
            '0x80070005' = 'access denied'
            '0x80240016' = 'another install is in progress, or a reboot is pending'
            '0x800F081F' = 'component store source files are missing'
            '0x800F0922' = 'installer failed - often space on the system partition'
            '0x8024200B' = 'the update handler failed to install the update'
        }

        # Download
        $notDownloaded = @()
        $toDownload = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $pending) {
            if (-not $u.IsDownloaded) { $toDownload.Add($u) | Out-Null }
        }
        if ($toDownload.Count -gt 0) {
            Log "Downloading $($toDownload.Count) update(s)..."
            $dl = $updateSession.CreateUpdateDownloader()
            $dl.Updates = $toDownload
            $dlResult = $dl.Download()
            Log "Download finished. ResultCode=$($dlResult.ResultCode)"

            # An update that did not download is never handed to the installer,
            # so nothing further down would mention it.
            for ($i = 0; $i -lt $toDownload.Count; $i++) {
                $u = $toDownload.Item($i)
                if ($u.IsDownloaded) { continue }
                $code = 0
                try { $code = $dlResult.GetUpdateResult($i).HResult } catch { }
                $why = "not downloaded"
                if ($code) {
                    $hex  = '0x{0:X8}' -f $code
                    $why += " - $hex"
                    if ($hints.ContainsKey($hex)) { $why += " - $($hints[$hex])" }
                }
                $notDownloaded += "$($u.Title) ($why)"
                Log "  NOT DOWNLOADED: $($u.Title) ($why)"
            }
        } else {
            Log "All updates already downloaded"
        }

        # Install
        $toInstall = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $pending) {
            if ($u.IsDownloaded) { $toInstall.Add($u) | Out-Null }
        }

        if ($toInstall.Count -eq 0) {
            Log "No updates ready to install after download phase"
            $result = @{
                Success        = $false
                InstalledCount = 0
                FailedCount    = 0
                RebootRequired = $false
                Error          = "None of the $($pending.Count) update(s) could be downloaded: $($notDownloaded -join '; ')"
                Message        = "Download may have failed"
            }
        } else {
            Log "Installing $($toInstall.Count) update(s)..."
            $installer         = $updateSession.CreateUpdateInstaller()
            $installer.Updates = $toInstall
            $installResult     = $installer.Install()
            Log "Install finished. ResultCode=$($installResult.ResultCode) RebootRequired=$($installResult.RebootRequired)"

            # Per-update outcomes are kept, not just counted: the caller shows
            # which KBs failed, and "how many succeeded" alone cannot tell an
            # operator whether a server still needs attention.
            $ok = 0; $fail = $notDownloaded.Count
            $okList = @(); $failList = @($notDownloaded)
            for ($i = 0; $i -lt $toInstall.Count; $i++) {
                $ur    = $installResult.GetUpdateResult($i)
                $rc    = $ur.ResultCode
                $title = $toInstall.Item($i).Title
                if ($rc -eq 2) {
                    $ok++
                    $okList += $title
                    Log "  OK: $title"
                } else {
                    $fail++
                    # An aborted update can carry no HRESULT at all; saying
                    # 0x00000000 there would be worse than saying nothing.
                    $hex = if ($ur.HResult -ne 0) { '0x{0:X8}' -f $ur.HResult } else { $null }
                    if ($hex) {
                        $why = if ($hints.ContainsKey($hex)) { " - $($hints[$hex])" } else { "" }
                        $failList += "$title ($hex$why)"
                        Log "  FAILED: $title  hresult=$hex resultcode=$rc$why"
                    } else {
                        $failList += "$title (result code $rc)"
                        Log "  FAILED (code $rc, no hresult): $title"
                    }
                }
            }

            $sysInfo = New-Object -ComObject Microsoft.Update.SystemInfo
            if ($fail -gt 0) {
                $msg = "Installed $ok of $($pending.Count) update(s), $fail failed"
                $err = "$fail update(s) failed to install"
            } else {
                $msg = "Installed $ok update(s)"
                $err = $null
            }
            # Success means "the installer ran and reported per-update results",
            # not "everything installed" - $FailedCount carries that.
            $result = @{
                Success         = $true
                InstalledCount  = $ok
                FailedCount     = $fail
                InstalledTitles = $okList
                FailedTitles    = $failList
                RebootRequired  = $sysInfo.RebootRequired
                Error           = $err
                HeldBack        = $held
                Message         = $msg
            }
        }
    }
} catch {
    Log "EXCEPTION: $($_.Exception.Message)"
    $result = @{
        Success        = $false
        InstalledCount = 0
        FailedCount    = 0
        RebootRequired = $false
        Error          = $_.Exception.Message
        Message        = "Install failed"
    }
}
Log "Writing result JSON"
# Whoever waits for this file reads it the moment it exists, so it may only
# appear under its real name once it is complete. Retried, because a virus
# scanner may hold a new file for a moment and the result exists nowhere else.
$result | ConvertTo-Json -Depth 5 | Set-Content -Path "$ResultPath.tmp" -Encoding UTF8 -Force
for ($try = 1; $try -le 10; $try++) {
    try {
        Move-Item -LiteralPath "$ResultPath.tmp" -Destination $ResultPath -Force -ErrorAction Stop
        break
    } catch {
        Log "Result file not in place yet: $($_.Exception.Message)"
        Start-Sleep -Seconds 1
    }
}
Log "Done"
'@

# -- Scheduled-task wrapper that runs a payload as SYSTEM and reads results ---
# Creating a scheduled task is what gives the payload a SYSTEM token, and SYSTEM
# always has access to the Windows Update Agent COM objects - a delegated
# network token does not, which is the "Access denied" DCOM error this avoids.
#
# The payload, its log and its result file live in a directory writable only by
# SYSTEM and Administrators. %SystemRoot%\Temp, used previously, is writable by
# ordinary users: they could swap the script between the moment it is written
# and the moment SYSTEM executes it, i.e. escalate to SYSTEM.
#
# Every run also gets its own file names, so a manual scan racing the automatic
# post-reboot rescan can no longer read or delete the other's result file.
$script:RunAsSystemScript = {
    param(
        [string]$ServerName,
        [PSCredential]$Credential,
        [string]$Payload,
        [int]$TimeoutSeconds,
        [string]$Operation
    )
    # Whether the server was lost after the work had been handed to it. A
    # refusal or an error on the server does not count: that is an answer.
    $lost = $false
    try {
        $session = New-PSSession -ComputerName $ServerName -Credential $Credential -ErrorAction Stop
        try {
            $lost = $true
            $json = Invoke-Command -Session $session -ErrorAction Stop `
                -ArgumentList $Payload, $TimeoutSeconds, $Operation -ScriptBlock {
                param([string]$Code, [int]$Timeout, [string]$Op)

                # A scan says nothing about an install that is still going: the
                # update agent can answer a search while it works, and that
                # answer would be read as the result. So the server is asked
                # first. State, not existence: a task whose watch timed out
                # stays registered on purpose after it has ended.
                if ($Op -eq 'Scan') {
                    $running = $null
                    try {
                        $running = Get-ScheduledTask -TaskName 'SPT_Install_*' -ErrorAction SilentlyContinue |
                            Where-Object { $_.State -eq 'Running' } | Select-Object -First 1
                    } catch { }
                    if ($running) {
                        return (@{
                            Success        = $false
                            InstallRunning = $true
                            TaskName       = $running.TaskName
                            Error          = "An install is still running on the server (task '$($running.TaskName)')"
                            Message        = "Install still running"
                        } | ConvertTo-Json -Depth 3)
                    }
                }

                # -- Work directory writable only by SYSTEM and Administrators --
                # Any user may create folders in %ProgramData%, so one that is
                # already there may be a trap: a junction to a folder of theirs,
                # which the ACL below would not reach, or a folder they own.
                # Neither is repaired, only refused - SYSTEM runs what is in it.
                # Well-known SIDs are used so this holds on localised Windows.
                $workDir   = Join-Path $env:ProgramData 'ServerPatchTool'
                $sidSystem = [System.Security.Principal.SecurityIdentifier]'S-1-5-18'
                $sidAdmins = [System.Security.Principal.SecurityIdentifier]'S-1-5-32-544'
                $sidSelf   = [System.Security.Principal.WindowsIdentity]::GetCurrent().User

                $setRules = {
                    param($Acl)
                    $Acl.SetAccessRuleProtection($true, $false)
                    foreach ($rule in @($Acl.Access)) { $Acl.RemoveAccessRule($rule) | Out-Null }
                    foreach ($sid in @($sidSystem, $sidAdmins)) {
                        $Acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule(
                            $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
                    }
                }
                # Attributes of the entry itself, never of what a link points to.
                $getAttributes = {
                    try { [System.IO.File]::GetAttributes($workDir) } catch { $null }
                }
                $isPlainFolder = {
                    $a = & $getAttributes
                    $null -ne $a -and ($a -band [System.IO.FileAttributes]::Directory) -and
                        -not ($a -band [System.IO.FileAttributes]::ReparsePoint)
                }
                $refuse = {
                    param([string]$Why)
                    @{
                        Success = $false
                        Error   = "Refused to work in '$workDir' on ${env:COMPUTERNAME}: $Why. Someone may have planted it to run code as SYSTEM. Find out who created it, then remove it (rmdir removes a link without touching its target); the next run creates a proper one."
                        Message = "Unsafe working folder"
                    } | ConvertTo-Json -Depth 3
                }

                if ($null -eq (& $getAttributes)) {
                    # Created with its permissions already on: a folder that is
                    # restricted a moment later can be tampered with in between.
                    $fresh = New-Object System.Security.AccessControl.DirectorySecurity
                    & $setRules $fresh
                    [System.IO.Directory]::CreateDirectory($workDir, $fresh) | Out-Null
                }
                if (-not (& $isPlainFolder)) { return (& $refuse 'it is a link or not a folder') }

                $acl   = Get-Acl -LiteralPath $workDir -ErrorAction Stop
                $owner = $acl.GetOwner([System.Security.Principal.SecurityIdentifier])
                if ($owner -notin @($sidSystem, $sidAdmins, $sidSelf)) {
                    return (& $refuse "it belongs to $owner, not to the administrators")
                }

                # Re-assert the ACL on every run, in case it was loosened since.
                & $setRules $acl
                $acl.SetOwner($sidAdmins)
                Set-Acl -LiteralPath $workDir -AclObject $acl -ErrorAction Stop
                # Loose permissions would have let it be swapped until just now.
                if (-not (& $isPlainFolder)) { return (& $refuse 'it was replaced with a link') }

                # A run that times out deliberately leaves its script, log and
                # result file behind for diagnosis, so something has to collect
                # them eventually. A week is long enough to investigate and
                # short enough that the directory cannot grow without bound.
                Get-ChildItem -LiteralPath $workDir -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-7) } |
                    Remove-Item -Force -ErrorAction SilentlyContinue

                # -- Per-run file names ---------------------------------------
                $runId      = [guid]::NewGuid().ToString('N')
                $taskName   = "SPT_${Op}_$runId"
                $scriptPath = Join-Path $workDir "$runId.ps1"
                $resultPath = Join-Path $workDir "$runId.result.json"
                $logPath    = Join-Path $workDir "$runId.log"

                # The payload reads $ResultPath and $LogPath. Supplying them as
                # real variables is safer than rewriting the code with -replace.
                $prelude = "`$ResultPath = '$resultPath'" + [Environment]::NewLine +
                           "`$LogPath = '$logPath'" + [Environment]::NewLine
                Set-Content -Path $scriptPath -Value ($prelude + $Code) -Encoding UTF8 -Force

                $timedOut = $false
                $started  = $false
                $ended    = $false
                try {
                    $action = New-ScheduledTaskAction -Execute "powershell.exe" `
                                -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
                    $principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" `
                                -LogonType ServiceAccount -RunLevel Highest
                    Register-ScheduledTask -TaskName $taskName -Action $action `
                                -Principal $principal -Force | Out-Null
                    Start-ScheduledTask -TaskName $taskName
                    $started = $true

                    # Poll for the result file, not for task state alone: right
                    # after Start-ScheduledTask the task can still report 'Ready',
                    # and treating that as "finished" abandoned tasks that had
                    # simply not started yet.
                    $elapsed = 0
                    $idle    = 0
                    do {
                        Start-Sleep -Seconds 2
                        $elapsed += 2
                        if (Test-Path -LiteralPath $resultPath) { break }
                        $task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
                        if ($task -and $task.State -eq 'Running') { $idle = 0 } else { $idle += 2 }
                    } while ($elapsed -lt $Timeout -and $idle -lt 30)
                    $ended = $true

                    $diag = ""
                    if (Test-Path -LiteralPath $logPath) {
                        $diag = Get-Content -Path $logPath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
                    }

                    if (Test-Path -LiteralPath $resultPath) {
                        return (Get-Content -Path $resultPath -Raw -Encoding UTF8)
                    }
                    if ($elapsed -ge $Timeout) {
                        # Running out of time is not a failure of the payload -
                        # it is this tool giving up on watching. The task is
                        # left registered and its log left on disk: deleting the
                        # task definition would not stop an install that is
                        # under way, it would only throw away the only record of
                        # what happened. A later scan reports the real outcome.
                        $timedOut = $true
                        $where = "Task '$taskName' was left running on $env:COMPUTERNAME; log: $logPath"
                        return (@{
                            Success  = $false
                            TimedOut = $true
                            TaskName = $taskName
                            LogPath  = $logPath
                            Error    = "$Op still going after $([int]($Timeout / 60)) minutes. $where. Log so far: $diag"
                            Message  = "Still running"
                        } | ConvertTo-Json -Depth 3)
                    }
                    $err = "Result file not created. "
                    if ($diag) { $err += "Log: $diag" }
                    else       { $err += "No diagnostic log found - the task may have failed to start." }
                    return (@{ Success = $false; Error = $err; Message = "Task failed" } | ConvertTo-Json -Depth 3)
                } finally {
                    # Kept on purpose after a timeout - see the branch above. And
                    # after an interrupted watch: a dropped connection or Stop
                    # ends this block early while the install carries on, and
                    # the task is how a later scan finds out that it does.
                    $abandoned = ($Op -eq 'Install' -and $started -and -not $ended)
                    if (-not $timedOut -and -not $abandoned) {
                        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
                        Remove-Item -Path $scriptPath, $resultPath, "$resultPath.tmp", $logPath -Force -ErrorAction SilentlyContinue
                    }
                }
            }
            if (-not $json) { throw "The connection ended without a result" }
            $lost = $false
        } catch [System.Management.Automation.Remoting.PSRemotingTransportException] {
            throw
        } catch [System.Management.Automation.RemoteException] {
            $lost = $false
            throw
        } finally {
            Remove-PSSession $session -ErrorAction SilentlyContinue
        }
        return ($json | ConvertFrom-Json)
    } catch {
        return [PSCustomObject]@{
            Success        = $false
            Unconfirmed    = ($lost -and $Operation -eq 'Install')
            Updates        = @()
            Count          = 0
            InstalledCount = 0
            FailedCount    = 0
            RebootRequired = $false
            Error          = $_.Exception.Message
            Message        = "Connection failed"
        }
    }
}

# Timeouts for the SYSTEM payloads, in seconds.
$script:ScanTimeout = 600    # 10 min

# The install limit used to be 30 minutes and hardcoded, which is less than a
# Windows Server cumulative update routinely takes: the tool declared an error
# while the install was still perfectly healthy. It is now chosen in the
# toolbar, defaults to 90 minutes, and running out of it no longer destroys the
# evidence - see the timeout branch of $RunAsSystemScript.
$script:InstallTimeoutDefault = 5400   # 90 min

# -- Held-back updates --------------------------------------------------------
# One bad cumulative can fail on every server in the estate, and until the
# vendor fixes it the only way through the window was to let it fail again each
# time. Listing its KB here takes it out of every install until it is removed.
$script:ExcludedKBFile = Join-Path $script:CredDir "excluded-kb.json"
$script:ExcludedKB     = @()

# Accepts whatever the operator types - "KB5120238, 5034441 kb5000802" - and
# reduces it to bare numbers, because bare numbers are what the update agent
# reports back in KBArticleIDs.
function ConvertTo-KBNumbers {
    param([string]$Text)
    if (-not $Text) { return @() }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($token in ($Text -split '[^0-9A-Za-z]+')) {
        if (-not $token) { continue }
        $number = $token -replace '^[Kk][Bb]', ''
        # Anything that is not a KB number is dropped rather than passed on: it
        # would travel to every server and match nothing, which looks identical
        # to a working exclusion right up to the moment the update installs.
        if ($number -match '^\d+$' -and -not $out.Contains($number)) {
            $out.Add($number) | Out-Null
        }
    }
    # The leading comma matters. Returning a one-element array unrolls it into a
    # bare string, and a caller indexing [0] then gets the character "5" rather
    # than the KB number - which reads as a working exclusion right up to the
    # point where the update installs anyway.
    return ,@($out)
}

function Save-ExcludedKB {
    try {
        if ($script:ExcludedKB.Count -eq 0) {
            if (Test-Path -LiteralPath $script:ExcludedKBFile) {
                Remove-Item -LiteralPath $script:ExcludedKBFile -Force -ErrorAction SilentlyContinue
            }
            return
        }
        if (-not (Test-Path -LiteralPath $script:CredDir)) {
            New-Item -ItemType Directory -Path $script:CredDir -Force | Out-Null
        }
        # Always an array: a single held-back KB round-trips through ConvertTo-Json
        # as a bare string, and the next load would then hold back each of its
        # digits instead.
        ConvertTo-Json @($script:ExcludedKB) -Depth 2 |
            Set-Content -Path $script:ExcludedKBFile -Encoding UTF8 -Force
    } catch {
        Write-Log "Could not save the held-back KB list: $($_.Exception.Message)" "WARN"
    }
}

function Load-ExcludedKB {
    if (-not (Test-Path -LiteralPath $script:ExcludedKBFile)) { return @() }
    try {
        $raw = Get-Content -LiteralPath $script:ExcludedKBFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:ExcludedKB = ConvertTo-KBNumbers -Text (@($raw) -join ' ')
    } catch {
        Write-Log "The held-back KB list could not be read - starting with none" "WARN"
        $script:ExcludedKB = @()
    }
    if ($script:ExcludedKB.Count -gt 0) {
        Write-Log "Holding back $($script:ExcludedKB.Count) update(s): $(($script:ExcludedKB | ForEach-Object { "KB$_" }) -join ', ')"
    }
    return ,@($script:ExcludedKB)
}

# InputBox returns "" both for Cancel and for an emptied box, so an answer that
# would clear the list cannot be taken at its word. The same goes for text with
# no KB number in it. Split out so the tests can answer it.
function Confirm-ClearExcludedKB {
    $list = ($script:ExcludedKB | ForEach-Object { "KB$_" }) -join ', '
    $answer = [System.Windows.MessageBox]::Show(
        "No KB number was entered.`n`nStop holding back $list ? The next install will put them on.`n`nNo keeps the list as it is (the default).",
        "Held-back KBs", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning,
        [System.Windows.MessageBoxResult]::No)
    return ($answer -eq "Yes")
}

# Applies what the dialog returned. $false when the list was left alone.
function Update-ExcludedKB {
    param([string]$Text)
    # Not wrapped in @(): the list comes back as one object, and would count as 1.
    if ((ConvertTo-KBNumbers -Text $Text).Count -eq 0) {
        if ($script:ExcludedKB.Count -eq 0) { return $false }
        if (-not (Confirm-ClearExcludedKB)) { return $false }
    }
    Set-ExcludedKB -Text $Text | Out-Null
    return $true
}

# Kept out of the button so the parse, the save and the log line can be
# exercised without a dialog.
function Set-ExcludedKB {
    param([string]$Text)
    $script:ExcludedKB = ConvertTo-KBNumbers -Text $Text
    Save-ExcludedKB
    if ($script:ExcludedKB.Count -eq 0) {
        Write-Log "No updates are held back any more"
    } else {
        Write-Log "Holding back $(($script:ExcludedKB | ForEach-Object { "KB$_" }) -join ', ')"
    }
    return ,@($script:ExcludedKB)
}

# The exclusion list travels as a prelude line rather than as a parameter: the
# runner hands the payload over as text, so prepending an assignment keeps
# $script:InstallPayload itself a plain script that the validator can parse.
# The numbers are digits only by the time they get here, so there is nothing to
# quote around.
function Get-ExcludedKBPrelude {
    $quoted = @($script:ExcludedKB | ForEach-Object { "'$_'" }) -join ','
    return "`$ExcludedKB = @($quoted)`r`n"
}
function Get-InstallPayload { return (Get-ExcludedKBPrelude) + $script:InstallPayload }
function Get-ScanPayload    { return (Get-ExcludedKBPrelude) + $script:ScanPayload }

function Get-InstallTimeout {
    $item = $ui.cboInstallTimeout.SelectedItem
    if (-not $item) { return $script:InstallTimeoutDefault }
    $minutes = [int]($item.Content -replace '\D')
    if ($minutes -lt 1) { return $script:InstallTimeoutDefault }
    return ($minutes * 60)
}

# How long to keep watching for a server to come back. This used to be 30
# minutes hard-coded inside the monitor, which is short for a server that
# applies a cumulative update while booting - and unlike the install limit
# there was no way to raise it.
$script:RebootTimeoutDefault = 1800   # 30 min

function Get-RebootTimeout {
    $item = $ui.cboRebootTimeout.SelectedItem
    if (-not $item) { return $script:RebootTimeoutDefault }
    $minutes = [int]($item.Content -replace '\D')
    if ($minutes -lt 1) { return $script:RebootTimeoutDefault }
    return ($minutes * 60)
}

# Reboot: triggers the restart and records the boot time beforehand, so the
# monitor can later prove the machine really came back rather than guessing.
#
# The boot time is not taken from the server's clock. Windows moves that value
# whenever the clock is corrected, and a time service putting it right during
# the watch looked exactly like a completed reboot. What the server is asked for
# is how long it has been up, and the moment it booted is worked out on this
# computer's own steady counter, which no clock change touches.
$script:RebootScript = {
    param([string]$ServerName, [PSCredential]$Credential)
    $bootBefore = $null
    try {
        $session = New-PSSession -ComputerName $ServerName -Credential $Credential -ErrorAction Stop
        try {
            $uptime = Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock {
                $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
                ($os.LocalDateTime.ToUniversalTime() - $os.LastBootUpTime.ToUniversalTime()).TotalSeconds
            }
            $bootBefore = [System.Diagnostics.Stopwatch]::GetTimestamp() / [System.Diagnostics.Stopwatch]::Frequency - [double]$uptime
        } finally {
            Remove-PSSession $session -ErrorAction SilentlyContinue
        }

        # -Protocol WSMan keeps the reboot on the same channel as everything
        # else. The -ComputerName default is DCOM/RPC, which is routinely
        # blocked on servers where WinRM (5985) is open, so reboots failed on
        # hosts that scanned and patched fine.
        Restart-Computer -ComputerName $ServerName -Credential $Credential `
                         -Protocol WSMan -Force -ErrorAction Stop
        return [PSCustomObject]@{ Success = $true; Error = $null; BootBefore = $bootBefore }
    } catch {
        return [PSCustomObject]@{ Success = $false; Error = $_.Exception.Message; BootBefore = $bootBefore }
    }
}

# Post-reboot monitor. Confirms the reboot by watching for a NEW boot time.
#
# The previous version waited for the server to stop pinging, with a 120 s cap,
# and then fell through without an error if it was still up - which happens
# routinely when a server spends several minutes on "Working on updates" before
# it actually goes down. It then connected to the still-running pre-reboot OS
# and reported "Back Online", clearing RebootRequired and, in sequential mode,
# releasing the queue early.
#
# Comparing boot times removes that race and also makes the monitor tolerant of
# starting late (e.g. queued behind other jobs in the runspace pool): it does
# not need to observe the downtime window itself.
$script:RebootMonitorScript = {
    param([string]$ServerName, [PSCredential]$Credential, $BootBefore, [int]$TimeoutSeconds = 1800)

    # Probe over WinRM rather than ICMP: ping is commonly blocked by policy on
    # servers, and that made the old monitor report healthy hosts as offline.
    # Returns the moment the server booted, on the same counter as $BootBefore
    # (see $script:RebootScript), or $null when unreachable.
    $probe = {
        param([string]$Name, [PSCredential]$Cred)
        try {
            $s = New-PSSession -ComputerName $Name -Credential $Cred -ErrorAction Stop
            try {
                $uptime = Invoke-Command -Session $s -ErrorAction Stop -ScriptBlock {
                    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
                    ($os.LocalDateTime.ToUniversalTime() - $os.LastBootUpTime.ToUniversalTime()).TotalSeconds
                }
                return ([System.Diagnostics.Stopwatch]::GetTimestamp() / [System.Diagnostics.Stopwatch]::Frequency - [double]$uptime)
            } finally { Remove-PSSession $s -ErrorAction SilentlyContinue }
        } catch { return $null }
    }

    # A description that is never empty. Exception.Message on its own can be,
    # and that produced a log line reading only "Monitor error -", which said
    # that something had failed but nothing about what.
    $describe = {
        param($Record)
        $ex   = $Record.Exception
        $text = if ($ex -and $ex.Message) { $ex.Message } else { [string]$Record }
        if (-not $text) { $text = "no details available" }
        if ($ex) { "$($ex.GetType().Name): $text" } else { $text }
    }

    $attempts  = 0
    $sawDown   = $false
    $lastIssue = $null

    try {
        # Cumulative updates applied during shutdown/startup can take a while,
        # so how long to keep watching is the operator's call, not a constant.
        $minutes  = [int]($TimeoutSeconds / 60)
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 10
            $attempts++

            # One bad probe must not end the watch. The machine is rebooting,
            # so transient oddities are expected - a half-open WinRM listener,
            # a boot time that cannot be read yet - and letting one of them
            # escape stopped the tool from looking while the server was still
            # on its way back.
            try {
                $boot = & $probe $ServerName $Credential

                if ($null -eq $boot) {
                    # Unreachable: shutting down, or still booting.
                    $sawDown = $true
                    continue
                }
                if ($null -ne $BootBefore) {
                    # A minute's grace for a slow answer: the same boot never
                    # comes out at quite the same moment twice.
                    if ($boot - $BootBefore -gt 60) {
                        return [PSCustomObject]@{
                            Phase = "Online"; Error = $null; Attempts = $attempts
                        }
                    }
                    # Reachable with the same boot time: shutdown has not begun.
                } elseif ($sawDown) {
                    # No baseline was captured - fall back to down-then-up.
                    return [PSCustomObject]@{
                        Phase = "Online"; Error = $null; Attempts = $attempts
                    }
                }
            } catch {
                $lastIssue = & $describe $_
                $sawDown   = $true
            }
        }

        # Timed out. The ping here is diagnostic only, never a gate: it just
        # distinguishes "box is up, WinRM is not" from "box is gone".
        $trail = if ($lastIssue) { " Last problem seen: $lastIssue" } else { "" }
        $pingable = Test-Connection -ComputerName $ServerName -Count 2 -Quiet -ErrorAction SilentlyContinue
        if ($pingable) {
            return [PSCustomObject]@{
                Phase    = "WinRMTimeout"
                Error    = "Server answers ping but no completed reboot was confirmed within $minutes minutes.$trail"
                Attempts = $attempts
            }
        }
        return [PSCustomObject]@{
            Phase    = "Timeout"
            Error    = "Server did not come back within $minutes minutes.$trail"
            Attempts = $attempts
        }
    } catch {
        return [PSCustomObject]@{
            Phase    = "Error"
            Error    = (& $describe $_)
            Attempts = $attempts
        }
    }
}

# -- Async Job Runner ----------------------------------------------------------
# -State:    the account the job logs on to a server with, see Get-LogonState.
# -HoldFor:  the server it goes to. The job then waits until that account is
#            known to be good. Required for anything a batch runs.
# -Gate:     the job is the check the others are waiting for.
function Start-AsyncJob {
    param(
        [ScriptBlock]$ScriptBlock,
        [object[]]$Arguments,
        [ScriptBlock]$OnComplete,
        $State,
        [string]$HoldFor,
        [switch]$Gate
    )

    $ps = [PowerShell]::Create()
    $ps.RunspacePool = $script:RunspacePool
    $ps.AddScript($ScriptBlock) | Out-Null
    foreach ($arg in $Arguments) {
        $ps.AddArgument($arg) | Out-Null
    }

    # A waiting job is listed as active, so Stop reaches it and nothing takes
    # the run for finished; its handle just never completes.
    $hold = [bool]($HoldFor -and $State -and -not (Test-LogonAccepted -State $State))
    $job  = [PSCustomObject]@{
        PowerShell = $ps
        Handle     = if ($hold) { [PSCustomObject]@{ IsCompleted = $false } } else { $ps.BeginInvoke() }
        OnComplete = $OnComplete
        State      = $State
        Gate       = [bool]$Gate
        HeldFor    = if ($hold) { $HoldFor } else { "" }
        Probed     = $false
    }
    $script:ActiveJobs.Add($job)
    if ($hold) {
        $State.Held.Add($job)
        Step-LogonGate -State $State
    }
}

# Timer to check for completed async jobs
# -- Deferred re-checks --------------------------------------------------------
# A server left as "Still installing" never corrects itself: the install carries
# on under its own scheduled task and nothing reports back, so the row kept that
# status until somebody scanned by hand. These re-checks are how it eventually
# tells the truth on its own.
$script:PendingRechecks = [System.Collections.Generic.List[PSObject]]::new()
$script:RecheckInterval = 10   # minutes between attempts
$script:RecheckAttempts = 6    # so roughly an hour of trying in total

function Add-PendingRecheck {
    param([string]$ServerName)

    Remove-PendingRecheck -ServerName $ServerName
    $script:PendingRechecks.Add([PSCustomObject]@{
        ServerName = $ServerName
        DueAt      = (Get-Date).AddMinutes($script:RecheckInterval)
        Remaining  = $script:RecheckAttempts
    })
    Write-Log "$ServerName : will re-check in $($script:RecheckInterval) min to find out how the install ended"
}

function Remove-PendingRecheck {
    param([string]$ServerName)
    foreach ($p in @($script:PendingRechecks)) {
        if ($p.ServerName -eq $ServerName) { $script:PendingRechecks.Remove($p) | Out-Null }
    }
}

# Fires the re-checks that have come due. Walks a snapshot: the scan it starts
# can finish and change this list while the loop is still running.
function Step-PendingRechecks {
    $now = Get-Date

    foreach ($p in @($script:PendingRechecks)) {
        if ($p.DueAt -gt $now) { continue }

        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $p.ServerName } | Select-Object -First 1
        if (-not $entry) {
            $script:PendingRechecks.Remove($p) | Out-Null
            continue
        }

        # A status that only a completed scan can produce means the question
        # has been answered - by this re-check or by the operator.
        if ($entry.Status -like "Available*" -or
            $entry.Status -in @("Up to date", "Reboot Required", "Completed with errors")) {
            $script:PendingRechecks.Remove($p) | Out-Null
            Write-Log "$($p.ServerName) : install confirmed as finished - $($entry.Status)"
            continue
        }

        # Busy with something right now, including the previous re-check. Come
        # back shortly rather than spending an attempt on a server that cannot
        # answer yet.
        if ($entry.Status -in @("Scanning...", "Checking...", "Installing...", "Rebooting...")) {
            $p.DueAt = $now.AddMinutes(1)
            continue
        }

        $p.Remaining--
        if ($p.Remaining -lt 0) {
            $script:PendingRechecks.Remove($p) | Out-Null
            $waited = $script:RecheckAttempts * $script:RecheckInterval
            Update-ServerEntry -ServerName $p.ServerName -Properties @{
                Details = "Still unconfirmed after $waited minutes of re-checks. Scan manually once the server is free."
            }
            Write-Log "$($p.ServerName) : gave up re-checking after $waited min - scan manually" "WARN"
            continue
        }

        $p.DueAt = $now.AddMinutes($script:RecheckInterval)
        Write-Log "$($p.ServerName) : re-checking whether the install has finished"
        Invoke-ScanServer -ServerName $p.ServerName -NoProgress
    }
}

$script:JobTimer = [System.Windows.Threading.DispatcherTimer]::new()
$script:JobTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$script:JobTimer.Add_Tick({
    # Walk a snapshot, and drop each finished job before its callback runs.
    # Callbacks start new jobs - the next server of a sequential install, the
    # post-reboot monitor, the confirming rescan - which adds to $ActiveJobs.
    # Enumerating the live list threw "Collection was modified" out of the tick
    # as soon as that happened, leaving the finished job in the list to be
    # EndInvoke'd again on the next tick and logged as a phantom "Job error".
    foreach ($job in @($script:ActiveJobs)) {
        if (-not $job.Handle.IsCompleted) { continue }
        $script:ActiveJobs.Remove($job) | Out-Null
        try {
            $result = $job.PowerShell.EndInvoke($job.Handle)
            # Before the callback, not after: the callback may start the next
            # server, and a rejected logon should be counted before another one
            # is spent.
            Register-JobAuthOutcome -Result $result -State $job.State -Gate:([bool]$job.Gate)
            if ($job.OnComplete) {
                & $job.OnComplete $result
            }
        } catch {
            Write-Log "Job error: $($_.Exception.Message)" "ERROR"
        } finally {
            $job.PowerShell.Dispose()
        }
    }

    # After every finished job has been handled, so the teardown never runs
    # underneath a callback that is still going.
    Step-AuthLockdown | Out-Null

    Step-PendingRechecks

    # Contained: this runs twice a second, and one bad tick must not take the
    # job handling above down with it.
    try { Step-PatchWindow } catch { Write-Log "Patch window: $($_.Exception.Message)" "ERROR" }
    try { Step-BatchWatch | Out-Null } catch { Write-Log "Run report: $($_.Exception.Message)" "ERROR" }

    if ($script:ListChanged) { Save-ServerList }

    # Update progress
    if ($script:ActiveJobs.Count -eq 0) {
        Show-Progress -Visible $false
    }

    # Stop is only meaningful while there is something to stop.
    $ui.btnStop.IsEnabled = ($script:ActiveJobs.Count -gt 0 -or
                             $script:SequentialQueue.Count -gt 0 -or
                             $script:RebootQueue.Count -gt 0)
})
$script:JobTimer.Start()

# -- Update server entry in the grid (thread-safe) ----------------------------
function Update-ServerEntry {
    param(
        [string]$ServerName,
        [hashtable]$Properties
    )
    $script:ListChanged = $true
    $window.Dispatcher.Invoke([action]{
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $ServerName } | Select-Object -First 1
        if ($entry) {
            foreach ($key in $Properties.Keys) {
                $entry.$key = $Properties[$key]
            }
            # Force UI refresh
            $index = $script:ServerData.IndexOf($entry)
            if ($index -ge 0) {
                $script:ServerData.RemoveAt($index)
                $script:ServerData.Insert($index, $entry)
            }
        }
    })
}

# -- Server Operations ---------------------------------------------------------
# Shared tail for install jobs: Invoke-InstallServer and its sequential twin
# differed only in what they did afterwards.
function Complete-InstallResult {
    param([string]$ServerName, $Result)

    if ($Result.Success) {
        $failed = [int]$Result.FailedCount
        $reboot = if ($Result.RebootRequired) { "Yes" } else { "No" }

        # A partly failed install used to be reported as "Up to date" with
        # Available = 0 and the failure count buried in the Details text: the
        # operator saw a clean green row on a server where half the KBs had not
        # installed. Updates that failed are still outstanding, so they are
        # counted as available and the row gets a status of its own.
        if ($failed -gt 0) {
            $status  = "Completed with errors"
            $details = $Result.Message
            if ($Result.FailedTitles) { $details += ". Failed: $(@($Result.FailedTitles) -join '; ')" }
        } elseif ($Result.RebootRequired) {
            $status  = "Reboot Required"
            $details = $Result.Message
        } else {
            $status  = "Up to date"
            $details = $Result.Message
        }

        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status         = $status
            Installed      = $Result.InstalledCount.ToString()
            Available      = $failed.ToString()
            RebootRequired = $reboot
            Details        = $details
            InstallIssue   = if ($failed -gt 0) {
                "$failed update(s) failed in the last install: $(@($Result.FailedTitles) -join '; ')"
            } else { "" }
        }
        $level = if ($failed -gt 0) { "WARN" } else { "INFO" }
        Write-Log "$ServerName : $($Result.Message)$(if($Result.RebootRequired){' - reboot required'})" $level
        if ($failed -gt 0) {
            foreach ($t in @($Result.FailedTitles)) { Write-Log "$ServerName :   failed - $t" "WARN" }
        }

        # Everything above is the installer's own account of what it did. It is
        # confirmed against the server, because that is the only thing that can
        # distinguish "installed" from "reported as installed". A server waiting
        # on a reboot is skipped here - the post-reboot monitor rescans anyway,
        # and a scan before the reboot would only repeat what is already known.
        if (-not $Result.RebootRequired) {
            Write-Log "$ServerName : verifying with a rescan"
            Invoke-ScanServer -ServerName $ServerName -NoProgress
        }
    } elseif ($Result.TimedOut) {
        # The install did not fail - the tool stopped watching it. Saying
        # "Error" here would be a lie and would hide a run that is still going.
        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status  = "Still installing"
            Details = "Stopped watching after the time limit. The install is still running on the server; re-checking every $($script:RecheckInterval) min. $($Result.Error)"
        }
        Write-Log "$ServerName : $($Result.Error)" "WARN"
        Add-PendingRecheck -ServerName $ServerName
    } elseif ($Result.Unconfirmed) {
        # The connection failed, not the install: that runs under its own task
        # and does not need this tool. "Error" would let a reboot through.
        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status  = "Still installing"
            Details = "Lost contact during the install, which may still be running on the server; re-checking every $($script:RecheckInterval) min. $($Result.Error)"
        }
        Write-Log "$ServerName : lost contact during the install - $($Result.Error)" "WARN"
        Add-PendingRecheck -ServerName $ServerName
    } else {
        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status       = "Error"
            Details      = "Install error: $($Result.Error)"
            InstallIssue = "The last install ended in an error: $($Result.Error)"
        }
        Write-Log "$ServerName : Install failed - $($Result.Error)" "ERROR"
    }
    Step-Progress
}

# Shared tail for post-reboot monitor jobs. The single, sequential and parallel
# reboot paths each carried an identical copy of this block, so every fix had
# to be made in three places.
#
# -HandOnAfterScan: the rescan it starts is also what advances the sequential
# reboot queue (a patch window verifies each server before the next reboot).
# Returns $true when a scan took that job over, so the caller must not advance
# the queue itself; $false when no scan was started and the caller should.
function Complete-RebootMonitor {
    param([string]$ServerName, $Monitor, [switch]$HandOnAfterScan)

    $handedOn = $false
    # Neither losing the monitor nor an error inside it proves anything about
    # the server, so both now fall back to the one check that does - a scan.
    # A job that produced no output at all used to land in the default branch
    # and be logged as "Monitor error -" with nothing after it: the tool called
    # the server broken and stopped watching, without saying why, while the
    # machine was very likely on its way back up.
    $phase = if ($null -eq $Monitor) { $null } else { $Monitor.Phase }

    switch ($phase) {
        "Online" {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status         = "Back Online"
                RebootRequired = "No"
                Details        = "Server came back online at $(Get-Date -Format 'HH:mm:ss'). Re-scanning..."
            }
            Write-Log "$ServerName : Back online - starting post-reboot scan"
            # Nothing survives a reboot, so there is no install left to ask about.
            Remove-PendingRecheck -ServerName $ServerName
            # -NoProgress: this rescan belongs to the reboot batch that is
            # already being counted, not to a scan batch of its own.
            Invoke-ScanServer -ServerName $ServerName -NoProgress -ThenStepRebootQueue:$HandOnAfterScan
            $handedOn = [bool]$HandOnAfterScan
        }
        "Timeout" {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = "Offline"
                Details = "Server did not respond after reboot. $($Monitor.Error)"
            }
            Write-Log "$ServerName : Post-reboot timeout - server not responding" "WARN"
        }
        "WinRMTimeout" {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = "Partially Online"
                Details = "Server responds to ping but WinRM is not ready. $($Monitor.Error)"
            }
            Write-Log "$ServerName : Pingable but WinRM not ready" "WARN"
        }
        default {
            $reason =
                if     ($null -eq $Monitor) { "the monitor job returned no result" }
                elseif ($Monitor.Error)     { $Monitor.Error }
                elseif ($phase)             { "the monitor reported '$phase' without a reason" }
                else                        { "the monitor result carried no phase" }

            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = "Reboot issued"
                Details = "Lost track of the reboot: $reason. Re-scanning to find out whether the server is back."
            }
            Write-Log "$ServerName : lost track of the reboot - $reason; re-scanning instead" "WARN"
            Invoke-ScanServer -ServerName $ServerName -NoProgress -ThenStepRebootQueue:$HandOnAfterScan
            $handedOn = [bool]$HandOnAfterScan
        }
    }
    Step-Progress
    return $handedOn
}

# Starts the watch that proves a server really came back, and hands the queue on
# afterwards when a sequential run is waiting for it.
#
# This has to be a function. A completion callback is a closure, and a closure
# is bound to a module of its own: it sees only the local variables copied into
# it when it was created. Two consequences bit here. A $script: variable read
# from inside one comes out empty - so launching the monitor from within the
# reboot callback passed a null script block to the job, which then finished
# instantly with no output at all. And a closure created inside another closure
# captures nothing, so the callback had no server name in it: the fallback
# rescan went out with an empty -ComputerName and failed on the spot. Both are
# visible in the log as a monitor that "returned no result" one second after
# the reboot, followed by lines with no server name in them.
# Applies the result of an Active Directory query to the grid. A function for
# the same reason as Start-RebootMonitor: this ran inside a completion closure,
# where $script:ServerData and $window are both empty. The duplicate check
# therefore passed for every name, and the add that followed was made on
# nothing at all.
#
# No dispatcher hop here: completion callbacks are delivered by a
# DispatcherTimer, so this is already on the UI thread.
function Complete-ADImport {
    param($Result)

    if (-not $Result.Success) {
        Write-Log "AD query failed: $($Result.Error)" "ERROR"
        Update-StatusBar "AD query failed"
        return
    }

    $added = 0
    foreach ($name in $Result.Servers) {
        if (-not ($script:ServerData | Where-Object { $_.ServerName -eq $name.ToUpper() })) {
            $script:ServerData.Add((New-ServerEntry -Name $name))
            $added++
        }
    }
    Update-ServerCount
    Save-ServerList
    Write-Log "AD query complete: found $($Result.Servers.Count) servers, added $added new"
    Update-StatusBar "Added $added servers from Active Directory"
}

function Start-RebootMonitor {
    param([string]$ServerName, $BootBefore, [switch]$Sequential)

    $monCred = Get-ServerCredential -ServerName $ServerName
    # Read here, not in the callback: a closure does not see $script: state.
    $verify = [bool]($Sequential -and $script:RebootVerifyScan)
    Start-AsyncJob -ScriptBlock $script:RebootMonitorScript `
                   -Arguments @($ServerName, $monCred, $BootBefore, (Get-RebootTimeout)) `
                   -OnComplete {
        param($monResult)
        $out = @(Complete-RebootMonitor -ServerName $ServerName -Monitor ($monResult | Select-Object -First 1) -HandOnAfterScan:$verify)
        # When the verifying scan has taken over, it advances the queue once it
        # is done - doing it here as well would reboot the next server early.
        if ($Sequential -and -not ($out -contains $true)) { Step-RebootQueue }
    }.GetNewClosure()
}

# Stops this tool from starting or watching anything further.
#
# It cannot recall work already handed to a server: an install that has begun
# runs to completion under its own scheduled task, and a reboot that has been
# issued still happens. Statuses below say so rather than claiming everything
# was cancelled.
function Stop-AllOperations {
    # The guard stops runs too, and "Stopped by user" in the log for a halt the
    # user did not ask for would send the next investigation the wrong way.
    param([string]$Reason = "Stopped by user")

    # Empty the queues first, so no completion handler can start the next server.
    $script:SequentialQueue.Clear()
    $script:RebootQueue.Clear()
    $script:SequentialRunning  = $false
    $script:RebootQueueRunning = $false
    $script:RebootVerifyScan   = $false
    # Remembered before the list goes: a scan stopped half way leaves these as
    # unanswered as they were.
    $unconfirmed = @($script:PendingRechecks | ForEach-Object { $_.ServerName })
    $script:PendingRechecks.Clear()

    # A schedule left armed after Stop would take servers down at night that
    # the operator had just asked the tool to leave alone.
    if ($script:PatchWindow) { Clear-PatchWindow -Reason $Reason }

    # A stopped run has no result worth mailing as "finished". The halt itself
    # is reported by the guard that raised it.
    $script:BatchWatches = @()

    # Jobs that were still waiting for the logon check: nothing reached these
    # servers, whatever the row says.
    $untouched = @($script:ActiveJobs | Where-Object { $_.HeldFor } | ForEach-Object { $_.HeldFor })

    $stopped = $script:ActiveJobs.Count
    foreach ($job in @($script:ActiveJobs)) {
        try { $job.PowerShell.Stop() }    catch { }
        try { $job.PowerShell.Dispose() } catch { }
    }
    $script:ActiveJobs.Clear()
    Clear-LogonGate

    $script:ProgressTotal = 0
    $script:ProgressDone  = 0
    Show-Progress -Visible $false

    foreach ($s in @($script:ServerData)) {
        if ($s.ServerName -in $untouched -and $s.ServerName -notin $unconfirmed) {
            Update-ServerEntry -ServerName $s.ServerName -Properties @{
                Status  = "Cancelled"
                Details = "Stopped while waiting for the logon check. Nothing was sent to the server."
            }
            continue
        }
        switch -Wildcard ($s.Status) {
            "Scanning*" {
                if ($s.ServerName -in $unconfirmed) {
                    Update-ServerEntry -ServerName $s.ServerName -Properties @{
                        Status  = "Still installing"
                        Details = "Re-check stopped. The install may still be running on the server - rescan to see the result."
                    }
                } else {
                    Update-ServerEntry -ServerName $s.ServerName -Properties @{
                        Status  = "Cancelled"
                        Details = "Scan cancelled"
                    }
                }
            }
            "Checking*" {
                if ($s.ServerName -in $unconfirmed) {
                    Update-ServerEntry -ServerName $s.ServerName -Properties @{
                        Status  = "Still installing"
                        Details = "Stopped before a new install began. The previous one may still be running on the server - rescan to see the result."
                    }
                } else {
                    Update-ServerEntry -ServerName $s.ServerName -Properties @{
                        Status  = "Cancelled"
                        Details = "Stopped during the check before the install. Nothing was installed."
                    }
                }
            }
            "Installing*" {
                # Not "Cancelled": Stop does not reach the server, and a server
                # that reads as free is one Reboot All will take down.
                Update-ServerEntry -ServerName $s.ServerName -Properties @{
                    Status  = "Still installing"
                    Details = "Stopped watching. The install may still be running on the server - rescan to see the result."
                }
            }
            "Rebooting*" {
                Update-ServerEntry -ServerName $s.ServerName -Properties @{
                    Status  = "Rebooting (unmonitored)"
                    Details = "Reboot was already issued. Monitoring stopped - rescan once the server is back."
                }
            }
        }
    }

    Update-StatusBar "Stopped"
    Write-Log "${Reason}: $stopped job(s) cancelled, queues cleared" "WARN"
}

# Whether the last thing known about this server is an install nobody has seen
# the end of. Asked before a scan overwrites the status that says so.
function Test-InstallUnconfirmed {
    param([string]$ServerName)
    if (@($script:PendingRechecks | Where-Object { $_.ServerName -eq $ServerName }).Count -gt 0) { return $true }
    $entry = $script:ServerData | Where-Object { $_.ServerName -eq $ServerName } | Select-Object -First 1
    return [bool]($entry -and $entry.Status -eq "Still installing")
}

# Named, not folded into the scan's callback: it reads the row and the pending
# re-checks, and a closure sees neither.
function Complete-ScanResult {
    param([string]$ServerName, $Result, [bool]$InstallUnconfirmed)

    $r = $Result
    if ($r.Success) {
        $status = if ($r.Count -gt 0) { "Available ($($r.Count))" } else { "Up to date" }
        $reboot = if ($r.RebootRequired) { "Yes" } else { "No" }
        $details = if ($r.Count -gt 0) {
            ($r.Updates | ForEach-Object { "KB$($_.KB): $($_.Title)" }) -join "; "
        } else { "No pending updates" }
        $held = @($r.HeldBack | Where-Object { $_ })
        if ($held.Count -gt 0) { $details += ". Held back, not counted: $($held -join '; ')" }

        # The scan knows what is missing, not why. Without this, a failed
        # install turned into an ordinary "Available (1)" a minute later and
        # the failure code was gone from the grid and from every report. The
        # status itself stays "Available", because that is what Install picks
        # up for another try. Nothing outstanding and no reboot pending means
        # the failure has been overtaken, and it is dropped.
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $ServerName } | Select-Object -First 1
        $issue = if ($entry) { [string]$entry.InstallIssue } else { "" }
        if ($r.Count -eq 0 -and -not $r.RebootRequired) { $issue = "" }
        if ($issue) { $details = "$issue. Scan: $details" }

        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status         = $status
            Available      = $r.Count.ToString()
            RebootRequired = $reboot
            LastScan       = (Get-Date -Format "yyyy-MM-dd HH:mm")
            Details        = $details
            UpdateList     = $r.Updates
            InstallIssue   = $issue
        }
        Write-Log "$ServerName : $status$(if($held.Count -gt 0){" ($($held.Count) held back)"})$(if($r.RebootRequired){' (reboot required)'})"
        # Answered. Left queued, the re-check would go on casting doubt on this
        # server until it next came due.
        if (@($script:PendingRechecks | Where-Object { $_.ServerName -eq $ServerName }).Count -gt 0) {
            Remove-PendingRecheck -ServerName $ServerName
            Write-Log "$ServerName : install confirmed as finished - $status"
        }
    } elseif ($r.InstallRunning) {
        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status  = "Still installing"
            Details = "$($r.Error). Re-checking every $($script:RecheckInterval) min."
        }
        Write-Log "$ServerName : $($r.Error)" "WARN"
        # Starts the attempts afresh on purpose. They are there for a server
        # that does not answer; this one did, and said it is still working.
        Add-PendingRecheck -ServerName $ServerName
    } else {
        $errMsg = if ($r.Error -match "WinRM") { "WinRM connection failed" }
                  elseif ($r.Error -match "Access") { "Access denied" }
                  elseif ($r.Error -match "not found|resolve") { "Offline" }
                  else { $r.Error }

        if ($InstallUnconfirmed) {
            # A scan that did not get through is no evidence that the install
            # is over. "Error" would say it is, and an "Error" row is one a
            # patch window is allowed to reboot.
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = "Still installing"
                Details = "Not known whether the install has ended - the check failed: $errMsg"
            }
            Write-Log "$ServerName : could not check whether the install has ended - $errMsg" "WARN"
        } else {
            $displayStatus = if ($r.Error -match "not found|resolve") { "Offline" } else { "Error" }
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = $displayStatus
                Details = "Error: $errMsg"
            }
            Write-Log "$ServerName : $errMsg" "ERROR"
        }
    }
}

function Invoke-ScanServer {
    # -ThenStepRebootQueue: a patch window scans each server after it comes back
    # and only then takes the next one down, so the scan is what hands the
    # sequential reboot queue on - whatever the scan finds.
    param([string]$ServerName, [switch]$NoProgress, [switch]$ThenStepRebootQueue)

    if (-not (Ensure-Credential)) {
        if ($ThenStepRebootQueue) { Step-RebootQueue -AfterFailure }
        return
    }

    $unconfirmed = Test-InstallUnconfirmed -ServerName $ServerName
    Update-ServerEntry -ServerName $ServerName -Properties @{
        Status  = "Scanning..."
        Details = "Checking for available updates..."
    }
    Write-Log "Scanning $ServerName for updates..."

    $cred = Get-ServerCredential -ServerName $ServerName
    Start-AsyncJob -ScriptBlock $script:RunAsSystemScript -Arguments @($ServerName, $cred, (Get-ScanPayload), $script:ScanTimeout, 'Scan') `
                   -State (Get-LogonState -Credential $cred) -HoldFor $ServerName -OnComplete {
        param($result)
        Complete-ScanResult -ServerName $ServerName -Result ($result | Select-Object -First 1) -InstallUnconfirmed $unconfirmed
        if (-not $NoProgress) { Step-Progress }
        if ($ThenStepRebootQueue) { Step-RebootQueue }
    }.GetNewClosure()
}

# -- Pre-flight ---------------------------------------------------------------
# An install that runs the system drive dry fails with 0x80070070 about an hour
# in, having spent the window and changed nothing. A disabled update agent fails
# on the first call into it. Both facts cost one WinRM round trip to learn
# beforehand, so they are learned beforehand.
$script:MinFreeSpaceGB = 8

$script:PreflightScript = {
    param([string]$ServerName, [PSCredential]$Credential)
    try {
        $facts = Invoke-Command -ComputerName $ServerName -Credential $Credential -ErrorAction Stop -ScriptBlock {
            $sysDrive = $env:SystemDrive
            $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sysDrive'" -ErrorAction Stop
            $svc  = Get-CimInstance Win32_Service -Filter "Name='wuauserv'" -ErrorAction SilentlyContinue
            # The two places Windows records that it wants restarting. Either is
            # enough; neither is fatal on its own.
            $pending = $false
            foreach ($key in @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')) {
                if (Test-Path -LiteralPath $key) { $pending = $true }
            }
            [PSCustomObject]@{
                FreeSpaceGB   = [math]::Round(($disk.FreeSpace / 1GB), 1)
                ServiceExists = ($null -ne $svc)
                StartMode     = if ($svc) { "$($svc.StartMode)" } else { "" }
                RebootPending = $pending
            }
        }
        [PSCustomObject]@{ Success = $true; Error = ""; Facts = $facts }
    } catch {
        [PSCustomObject]@{ Success = $false; Error = $_.Exception.Message; Facts = $null }
    }
}

# Turns the facts into a verdict. Pure, and separate from the job that collects
# them, so the thresholds can be argued with in the tests rather than on a
# maintenance evening.
function Test-InstallPreflight {
    param($Result)

    if (-not $Result -or -not $Result.Success) {
        $why = if ($Result -and $Result.Error) { $Result.Error } else { "the check did not come back" }
        return [PSCustomObject]@{ Ok = $false; Blockers = @("the pre-flight check failed: $why"); Warnings = @() }
    }
    $facts = $Result.Facts
    if (-not $facts) {
        return [PSCustomObject]@{ Ok = $false; Blockers = @("the pre-flight check returned nothing"); Warnings = @() }
    }

    $blockers = @()
    $warnings = @()

    if ($facts.FreeSpaceGB -lt $script:MinFreeSpaceGB) {
        $blockers += "only $($facts.FreeSpaceGB) GB free on the system drive, $($script:MinFreeSpaceGB) GB wanted"
    }
    if (-not $facts.ServiceExists) {
        $blockers += "the Windows Update service is not present"
    } elseif ($facts.StartMode -eq 'Disabled') {
        $blockers += "the Windows Update service is disabled"
    }
    # Deliberately not a blocker: plenty of estates patch on top of a pending
    # reboot without trouble. It does explain a failure afterwards, which is the
    # reason for saying it out loud beforehand.
    if ($facts.RebootPending) {
        $warnings += "a reboot is already pending - the install may fail until it is taken"
    }

    return [PSCustomObject]@{ Ok = ($blockers.Count -eq 0); Blockers = $blockers; Warnings = $warnings }
}

function Start-InstallPreflight {
    param([string]$ServerName, [bool]$Sequential)

    Update-ServerEntry -ServerName $ServerName -Properties @{
        Status       = "Checking..."
        # Clear the count from the previous run. It is only written back when an
        # install succeeds, so leaving it meant a run that failed outright - a
        # dropped connection, a refusing update agent - kept showing yesterday's
        # number, as if those updates had just gone on.
        Installed    = "-"
        Details      = "Checking disk space and the update agent before installing..."
        InstallIssue = ""
    }

    $cred = Get-ServerCredential -ServerName $ServerName
    Start-AsyncJob -ScriptBlock $script:PreflightScript -Arguments @($ServerName, $cred) `
                   -State (Get-LogonState -Credential $cred) -HoldFor $ServerName -OnComplete {
        param($result)
        Complete-InstallPreflight -ServerName $ServerName -Sequential $Sequential -Result ($result | Select-Object -First 1)
    }.GetNewClosure()
}

function Test-ServerListed {
    param([string]$ServerName)
    return [bool]($script:ServerData | Where-Object { $_.ServerName -eq $ServerName } | Select-Object -First 1)
}

# Named, not folded into the callback above, for the usual reason: it reads and
# writes $script: state and hands the sequential queue on, and neither survives
# being done inside a closure.
function Complete-InstallPreflight {
    param([string]$ServerName, [bool]$Sequential, $Result)

    # Taken off the list while it was being checked: that is the last moment
    # at which leaving it alone is still possible.
    if (-not (Test-ServerListed -ServerName $ServerName)) {
        Write-Log "$ServerName : install not started - no longer in the server list" "WARN"
        Step-Progress
        if ($Sequential) { Step-SequentialInstallQueue }
        return $false
    }

    $verdict = Test-InstallPreflight -Result $Result
    foreach ($warning in $verdict.Warnings) {
        Write-Log "$ServerName : $warning" "WARN"
    }

    if (-not $verdict.Ok) {
        $why = $verdict.Blockers -join '; '
        Update-ServerEntry -ServerName $ServerName -Properties @{
            Status  = "Blocked"
            Details = "Install not started: $why"
        }
        Write-Log "$ServerName : install not started - $why" "ERROR"
        # The server still counted towards the batch, and a sequential queue
        # that is not handed on here simply stops.
        Step-Progress
        if ($Sequential) { Step-SequentialInstallQueue }
        return $false
    }

    Start-InstallJob -ServerName $ServerName -Sequential $Sequential
    return $true
}

# The install proper. Single and sequential runs differed only in what they did
# afterwards, which is now the one parameter.
function Start-InstallJob {
    param([string]$ServerName, [bool]$Sequential)

    $holding = if ($script:ExcludedKB.Count -gt 0) {
        " (holding back $(($script:ExcludedKB | ForEach-Object { "KB$_" }) -join ', '))"
    } else { "" }
    $mode = if ($Sequential) { " (sequential)" } else { "" }

    Update-ServerEntry -ServerName $ServerName -Properties @{
        Status    = "Installing..."
        Installed = "-"
        Details   = "Downloading and installing updates$holding$mode..."
    }
    Write-Log "Installing updates on $ServerName$mode$holding"

    $cred = Get-ServerCredential -ServerName $ServerName
    Start-AsyncJob -ScriptBlock $script:RunAsSystemScript -Arguments @($ServerName, $cred, (Get-InstallPayload), (Get-InstallTimeout), 'Install') `
                   -State (Get-LogonState -Credential $cred) -HoldFor $ServerName -OnComplete {
        param($result)
        Complete-InstallResult -ServerName $ServerName -Result ($result | Select-Object -First 1)
        if ($Sequential) { Step-SequentialInstallQueue }
    }.GetNewClosure()
}

function Invoke-InstallServer {
    param([string]$ServerName)

    if (-not (Ensure-Credential)) { return }
    Start-InstallPreflight -ServerName $ServerName -Sequential $false
}

function Invoke-RebootServer {
    param([string]$ServerName)

    if (-not (Ensure-Credential)) { return }

    $confirm = [System.Windows.MessageBox]::Show(
        "Are you sure you want to reboot $($ServerName)?",
        "Confirm Reboot",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning
    )
    if ($confirm -ne "Yes") { return }

    Update-ServerEntry -ServerName $ServerName -Properties @{
        Status  = "Rebooting..."
        Details = "Reboot initiated..."
    }
    Write-Log "Rebooting $ServerName..."

    $cred = Get-ServerCredential -ServerName $ServerName
    Start-AsyncJob -ScriptBlock $script:RebootScript -Arguments @($ServerName, $cred) `
                   -State (Get-LogonState -Credential $cred) -HoldFor $ServerName -OnComplete {
        param($result)
        $r = $result | Select-Object -First 1
        if ($r.Success) {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status         = "Rebooting..."
                RebootRequired = "Pending"
                Details        = "Reboot initiated at $(Get-Date -Format 'HH:mm:ss'). Monitoring server..."
            }
            Write-Log "$ServerName : Reboot initiated - monitoring until back online"

            Start-RebootMonitor -ServerName $ServerName -BootBefore $r.BootBefore
        } else {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = "Error"
                Details = "Reboot failed: $($r.Error)"
            }
            Write-Log "$ServerName : Reboot failed - $($r.Error)" "ERROR"
        }
    }.GetNewClosure()
}

# -- Event Handlers ------------------------------------------------------------

# Add servers
$ui.btnAddServer.Add_Click({
    # Not $input: that is an automatic variable holding the pipeline enumerator.
    $entered = $ui.txtServerName.Text.Trim()
    if (-not $entered) { return }

    $names = $entered -split '[,;\s]+' | Where-Object { $_ } | ForEach-Object { $_.Trim().ToUpper() }
    foreach ($name in $names) {
        if ($script:ServerData | Where-Object { $_.ServerName -eq $name }) {
            Write-Log "$name is already in the list" "WARN"
            continue
        }
        $entry = New-ServerEntry -Name $name
        $script:ServerData.Add($entry)
        Write-Log "Added server: $name"
    }
    $ui.txtServerName.Clear()
    Update-ServerCount
    Save-ServerList
})

# Allow Enter key in the server name textbox
$ui.txtServerName.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq "Return") {
        $ui.btnAddServer.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    }
})

# Browse AD
$ui.btnBrowseAD.Add_Click({
    try {
        $ou = [Microsoft.VisualBasic.Interaction]::InputBox(
            "Enter the OU distinguished name to search (leave empty for all servers):`n`nExample: OU=Servers,DC=contoso,DC=com",
            "Browse Active Directory",
            ""
        )
    } catch {
        # Fallback if VisualBasic not available
        $ou = ""
    }

    Write-Log "Querying Active Directory for servers..."
    Update-StatusBar "Querying Active Directory..."

    $cred = if ($script:DefaultCredentialLabel) { $script:Credentials[$script:DefaultCredentialLabel] } else { $null }
    Start-AsyncJob -State (Get-LogonState -Credential $cred) -ScriptBlock {
        param([string]$OU, [PSCredential]$Credential)
        try {
            $params = @{
                Filter     = 'OperatingSystem -like "*Server*"'
                Properties = @('Name', 'OperatingSystem', 'Enabled')
            }
            if ($OU) { $params.SearchBase = $OU }
            if ($Credential) { $params.Credential = $Credential }

            $servers = Get-ADComputer @params |
                Where-Object { $_.Enabled -eq $true } |
                Select-Object -ExpandProperty Name |
                Sort-Object
            return [PSCustomObject]@{ Success = $true; Servers = $servers; Error = $null }
        } catch {
            return [PSCustomObject]@{ Success = $false; Servers = @(); Error = $_.Exception.Message }
        }
    } -Arguments @($ou, $cred) -OnComplete {
        param($result)
        Complete-ADImport -Result ($result | Select-Object -First 1)
    }
})

# Import from file
$ui.btnImportFile.Add_Click({
    $dlg = [Microsoft.Win32.OpenFileDialog]::new()
    $dlg.Filter = "Text files (*.txt;*.csv)|*.txt;*.csv|All files (*.*)|*.*"
    $dlg.Title = "Import Server List"
    if ($dlg.ShowDialog()) {
        $names = Get-Content $dlg.FileName | ForEach-Object {
            ($_ -split '[,;\t]')[0].Trim()
        } | Where-Object { $_ -and $_ -notmatch '^\s*#' }

        $added = 0
        foreach ($name in $names) {
            $upper = $name.ToUpper()
            if (-not ($script:ServerData | Where-Object { $_.ServerName -eq $upper })) {
                $script:ServerData.Add((New-ServerEntry -Name $name))
                $added++
            }
        }
        Update-ServerCount
        Save-ServerList
        Write-Log "Imported $added servers from file"
    }
})

# Remove selected
$ui.btnRemoveSelected.Add_Click({
    $toRemove = @($script:ServerData | Where-Object { $_.Selected })
    foreach ($s in $toRemove) {
        $script:ServerData.Remove($s) | Out-Null
    }
    Update-ServerCount
    if ($toRemove.Count -gt 0) {
        Save-ServerList
        Write-Log "Removed $($toRemove.Count) server(s)"
    }
})

# Clear all
$ui.btnClearAll.Add_Click({
    $confirm = [System.Windows.MessageBox]::Show(
        "Remove all servers from the list?", "Confirm",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Question
    )
    if ($confirm -eq "Yes") {
        $script:ServerData.Clear()
        Update-ServerCount
        Save-ServerList
        Write-Log "Cleared all servers"
    }
})

# Scan Selected (only checked servers)
$ui.btnScanSelected.Add_Click({
    if (-not (Ensure-Credential)) { return }
    $servers = @($script:ServerData | Where-Object { $_.Selected })
    if ($servers.Count -eq 0) {
        [System.Windows.MessageBox]::Show(
            "No servers are checked. Use the checkboxes to select servers first.",
            "No Selection", "OK", "Information"
        )
        return
    }

    Sync-RunspacePool
    Start-ProgressBatch -Total $servers.Count
    Update-StatusBar "Scanning $($servers.Count) selected server(s)..."

    foreach ($s in $servers) {
        Invoke-ScanServer -ServerName $s.ServerName
    }
})

# Scan All (every server in the list)
$ui.btnScanAll.Add_Click({
    if (-not (Ensure-Credential)) { return }
    $servers = @($script:ServerData)
    if ($servers.Count -eq 0) { return }

    Sync-RunspacePool
    Start-ProgressBatch -Total $servers.Count
    Update-StatusBar "Scanning ALL $($servers.Count) server(s)..."

    foreach ($s in $servers) {
        Invoke-ScanServer -ServerName $s.ServerName
    }
})

# -- Sequential Install Logic --------------------------------------------------
# Advances the install queue: next server, or wind the run down.
#
# This has to be a function rather than a few lines in the completion callback.
# Those callbacks are created with .GetNewClosure(), and a closure is bound to a
# module of its own: reading $script: still works and method calls like
# Dequeue() still mutate the real object, but a plain assignment such as
# "$script:SequentialRunning = $false" lands in the closure's own scope and
# never reaches the variable Start-InstallBatch reads. The flag stayed $true for
# the rest of the session, so every later batch was refused with "a sequential
# run is still in progress" until the tool was restarted. A function keeps the
# session state it was defined in, so its writes land where they are read.
function Step-SequentialInstallQueue {
    # A server taken off the list while it was queued is not to be touched.
    $next = $null
    while (-not $next -and $script:SequentialQueue.Count -gt 0) {
        $name = $script:SequentialQueue.Dequeue()
        if (Test-ServerListed -ServerName $name) { $next = $name; break }
        Write-Log "Sequential install: not installing on $name - no longer in the server list" "WARN"
        Step-Progress
    }

    if ($next) {
        Update-StatusBar "Installing on $next... ($($script:SequentialQueue.Count) remaining in queue)"
        Invoke-InstallServerSequential -ServerName $next
    } else {
        $script:SequentialRunning = $false
        Update-StatusBar "Sequential install complete"
        Show-Progress -Visible $false
        Write-Log "Sequential install queue completed"
    }
}

function Invoke-InstallServerSequential {
    param([string]$ServerName)

    if (-not (Ensure-Credential)) {
        $script:SequentialRunning = $false
        return
    }
    Start-InstallPreflight -ServerName $ServerName -Sequential $true
}

# Helper function to run install on a list of servers (used by both Selected and All)
function Start-InstallBatch {
    param([array]$Servers, [string]$Label)

    if ($Servers.Count -eq 0) {
        [System.Windows.MessageBox]::Show(
            "No $Label servers have available updates. Scan first.",
            "No Updates", "OK", "Information"
        )
        return
    }

    # A second click used to Clear() the queue mid-flight: the running chain
    # lost its tail and two chains then advanced in parallel.
    if ($script:SequentialRunning -or $script:RebootQueueRunning) {
        [System.Windows.MessageBox]::Show(
            "A sequential run is still in progress. Wait for it to finish before starting another.",
            "Busy", "OK", "Information"
        )
        return
    }

    $isSequential = $ui.rbSequential.IsChecked
    $modeLabel = if ($isSequential) { "sequentially (one-by-one)" } else { "in parallel" }

    $confirm = [System.Windows.MessageBox]::Show(
        "Install updates on $($Servers.Count) $Label server(s) $modeLabel ?`n`nThis may take a while and some servers may require a reboot afterward.",
        "Confirm Install",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning
    )
    if ($confirm -ne "Yes") { return }

    Sync-RunspacePool
    Start-ProgressBatch -Total $Servers.Count
    $what = if ($Label) { "Install $Label" } else { "Install all" }
    Start-BatchWatch -Kind 'Install' -Label "$what$(if ($isSequential) { ' (sequential)' } else { ' (parallel)' })" `
                     -Servers @($Servers.ServerName) | Out-Null

    if ($isSequential) {
        $script:SequentialQueue.Clear()
        foreach ($s in $Servers) {
            $script:SequentialQueue.Enqueue($s.ServerName)
        }
        $script:SequentialRunning = $true
        $first = $script:SequentialQueue.Dequeue()
        Update-StatusBar "Installing on $first... ($($script:SequentialQueue.Count) remaining in queue)"
        Write-Log "Starting sequential install on $($Servers.Count) server(s)"
        Invoke-InstallServerSequential -ServerName $first
    } else {
        Update-StatusBar "Installing updates on $($Servers.Count) server(s) in parallel..."
        Write-Log "Starting parallel install on $($Servers.Count) server(s)"
        foreach ($s in $Servers) {
            Invoke-InstallServer -ServerName $s.ServerName
        }
    }
}

# Install Selected (only checked servers with available updates)
$ui.btnInstallSelected.Add_Click({
    if (-not (Ensure-Credential)) { return }
    $servers = @($script:ServerData | Where-Object { $_.Selected -and $_.Status -like "Available*" })
    Start-InstallBatch -Servers $servers -Label "selected"
})

# Install All (all servers with available updates, regardless of checkbox)
$ui.btnInstallAll.Add_Click({
    if (-not (Ensure-Credential)) { return }
    $servers = @($script:ServerData | Where-Object { $_.Status -like "Available*" })
    Start-InstallBatch -Servers $servers -Label ""
})

# Helper function to run reboot on a list of servers (used by both Selected and All)
# -- Sequential Reboot Logic ---------------------------------------------------
$script:RebootQueue = [System.Collections.Generic.Queue[string]]::new()
$script:RebootQueueRunning = $false
# Set by a patch window: each server is scanned after it comes back, and the
# scan - not the monitor - hands the queue on. Manual sequential reboots keep
# moving on as soon as the server is back.
$script:RebootVerifyScan = $false

# Advances the reboot queue. A function for the same reason as
# Step-SequentialInstallQueue: the callers are closures, and a flag cleared
# inside one of those never reaches the flag the batch buttons read.
# -AfterFailure only changes the wording - a failed reboot must not strand the
# servers queued behind it.
function Step-RebootQueue {
    param([switch]$AfterFailure)

    # The queue may be hours old by the time a server's turn comes: it may have
    # been taken off the list since, be in the middle of an install, or have
    # been rebooted by hand. So it is held to the same rules once more.
    $next = $null
    while (-not $next -and $script:RebootQueue.Count -gt 0) {
        $name = $script:RebootQueue.Dequeue()
        $pick = Get-PatchWindowRebootList -Servers @($name)
        if ($pick.Reboot.Count -gt 0) { $next = $name; break }

        $skipped = $pick.Skipped[0]
        Write-Log "Sequential reboot: not rebooting $name - $($skipped.Reason)" "WARN"
        Step-Progress
        $pw = $script:PatchWindow
        if ($pw -and $pw.Phase -eq 'Rebooting') {
            $pw.Queued  = @($pw.Queued | Where-Object { $_ -ne $name })
            $pw.Skipped = @($pw.Skipped) + $skipped
        }
    }

    if ($next) {
        $note = if ($AfterFailure) { " (previous failed)" } else { "" }
        Update-StatusBar "Rebooting $next... ($($script:RebootQueue.Count) remaining in queue)"
        Write-Log "Sequential reboot: proceeding to $next$note"
        Invoke-RebootServerSequential -ServerName $next
    } else {
        $script:RebootQueueRunning = $false
        $script:RebootVerifyScan   = $false
        Update-StatusBar "Sequential reboot complete"
        Show-Progress -Visible $false
        Write-Log "Sequential reboot queue completed"
        if ($script:PatchWindow -and $script:PatchWindow.Phase -eq 'Rebooting') { Complete-PatchWindow }
    }
}

function Invoke-RebootServerSequential {
    param([string]$ServerName)

    $cred = Get-ServerCredential -ServerName $ServerName

    Update-ServerEntry -ServerName $ServerName -Properties @{
        Status  = "Rebooting..."
        Details = "Rebooting (sequential mode)..."
    }
    Write-Log "Rebooting $ServerName (sequential mode)..."

    Start-AsyncJob -ScriptBlock $script:RebootScript -Arguments @($ServerName, $cred) `
                   -State (Get-LogonState -Credential $cred) -HoldFor $ServerName -OnComplete {
        param($result)
        $r = $result | Select-Object -First 1
        if ($r.Success) {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status         = "Rebooting..."
                RebootRequired = "Pending"
                Details        = "Reboot initiated at $(Get-Date -Format 'HH:mm:ss'). Waiting for server to come back..."
            }
            Write-Log "$ServerName : Reboot initiated - monitoring until back online"

            Start-RebootMonitor -ServerName $ServerName -BootBefore $r.BootBefore -Sequential
        } else {
            Update-ServerEntry -ServerName $ServerName -Properties @{
                Status  = "Error"
                Details = "Reboot failed: $($r.Error)"
            }
            Write-Log "$ServerName : Reboot failed - $($r.Error)" "ERROR"

            # A failed reboot must not strand the servers queued behind it.
            Step-RebootQueue -AfterFailure
        }
    }.GetNewClosure()
}

# Helper for parallel reboot (fires all at once with monitoring)
function Start-RebootParallel {
    param([array]$Servers)

    foreach ($s in $Servers) {
        Update-ServerEntry -ServerName $s.ServerName -Properties @{
            Status  = "Rebooting..."
            Details = "Reboot initiated..."
        }
        Write-Log "Rebooting $($s.ServerName)..."

        $cred = Get-ServerCredential -ServerName $s.ServerName
        Start-AsyncJob -ScriptBlock $script:RebootScript -Arguments @($s.ServerName, $cred) `
                       -State (Get-LogonState -Credential $cred) -HoldFor $s.ServerName -OnComplete {
            param($result)
            $r = $result | Select-Object -First 1
            $sn = $s.ServerName
            if ($r.Success) {
                Update-ServerEntry -ServerName $sn -Properties @{
                    Status         = "Rebooting..."
                    RebootRequired = "Pending"
                    Details        = "Reboot initiated at $(Get-Date -Format 'HH:mm:ss'). Monitoring server..."
                }
                Write-Log "$sn : Reboot initiated - monitoring until back online"

                Start-RebootMonitor -ServerName $sn -BootBefore $r.BootBefore
            } else {
                Update-ServerEntry -ServerName $sn -Properties @{
                    Status  = "Error"
                    Details = "Reboot failed: $($r.Error)"
                }
                Write-Log "$sn : Reboot failed - $($r.Error)" "ERROR"
            }
        }.GetNewClosure()
    }
}

# Separates the servers that can go down now from those in the middle of
# something. "Reboot required" is not enough on its own: the flag may be left
# from before an install that is running at this moment.
function Split-RebootCandidates {
    param([array]$Servers)
    $busy = @($Servers | Where-Object { $_ -and $_.Status -in $script:PatchWindowBusy })
    $note = if ($busy.Count -gt 0) {
        "Left out because they are busy: " + (@($busy | ForEach-Object { "$($_.ServerName) ($($_.Status))" }) -join ', ')
    } else { "" }
    return [PSCustomObject]@{
        Ready    = @($Servers | Where-Object { $_ -and $_.Status -notin $script:PatchWindowBusy })
        BusyNote = $note
    }
}

function Start-RebootBatch {
    param([array]$Servers, [string]$Label)

    $split   = Split-RebootCandidates -Servers $Servers
    $Servers = $split.Ready
    $busyNote = if ($split.BusyNote) { "`n`n$($split.BusyNote)" } else { "" }

    if ($Servers.Count -eq 0) {
        $none = if ($busyNote) { "No $Label server can be rebooted right now.$busyNote" } else { "No $Label servers require a reboot." }
        [System.Windows.MessageBox]::Show(
            $none,
            "No Reboot Needed", "OK", "Information"
        )
        return
    }

    # See the note in Start-InstallBatch: the queue must not be rebuilt while a
    # chain is still walking it.
    if ($script:SequentialRunning -or $script:RebootQueueRunning) {
        [System.Windows.MessageBox]::Show(
            "A sequential run is still in progress. Wait for it to finish before starting another.",
            "Busy", "OK", "Information"
        )
        return
    }

    $isSequential = $ui.rbSequential.IsChecked
    $modeLabel = if ($isSequential) { "sequentially (one-by-one, waiting for each to come back)" } else { "in parallel (all at once)" }

    $confirm = [System.Windows.MessageBox]::Show(
        "Reboot $($Servers.Count) $Label server(s) $modeLabel ?`n`n$($Servers.ServerName -join ', ')$busyNote`n`nThis will restart the servers!",
        "Confirm Reboot",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning
    )
    if ($confirm -ne "Yes") { return }

    # The question may have been open for a while, with jobs finishing and
    # starting behind it.
    $split   = Split-RebootCandidates -Servers $Servers
    $Servers = $split.Ready
    if ($split.BusyNote) { Write-Log "Reboot: $($split.BusyNote)" "WARN" }
    if ($Servers.Count -eq 0) { return }

    Sync-RunspacePool
    Start-ProgressBatch -Total $Servers.Count
    $what = if ($Label) { "Reboot $Label" } else { "Reboot all" }
    Start-BatchWatch -Kind 'Reboot' -Label "$what$(if ($isSequential) { ' (sequential)' } else { ' (parallel)' })" `
                     -Servers @($Servers.ServerName) | Out-Null

    if ($isSequential) {
        $script:RebootQueue.Clear()
        foreach ($s in $Servers) {
            $script:RebootQueue.Enqueue($s.ServerName)
        }
        $script:RebootQueueRunning = $true
        $first = $script:RebootQueue.Dequeue()
        Update-StatusBar "Rebooting $first... ($($script:RebootQueue.Count) remaining in queue)"
        Write-Log "Starting sequential reboot of $($Servers.Count) server(s)"
        Invoke-RebootServerSequential -ServerName $first
    } else {
        Update-StatusBar "Rebooting $($Servers.Count) server(s) in parallel..."
        Write-Log "Starting parallel reboot of $($Servers.Count) server(s)"
        Start-RebootParallel -Servers $Servers
    }
}

# Reboot Selected (only checked servers that need reboot)
$ui.btnRebootSelected.Add_Click({
    if (-not (Ensure-Credential)) { return }
    $servers = @($script:ServerData | Where-Object { $_.Selected -and $_.RebootRequired -eq "Yes" })
    Start-RebootBatch -Servers $servers -Label "selected"
})

# Reboot All (all servers that need reboot, regardless of checkbox)
$ui.btnRebootAll.Add_Click({
    if (-not (Ensure-Credential)) { return }
    $servers = @($script:ServerData | Where-Object { $_.RebootRequired -eq "Yes" })
    Start-RebootBatch -Servers $servers -Label ""
})

# -- Email notifications ------------------------------------------------------
# A night window is only useful if its result reaches someone. The report goes
# to the log either way; this puts it in the operator's inbox as well.
#
# Sending never blocks the window and never fails a run: a dead relay is a WARN
# in the log and nothing else, because the run itself was fine.
$script:SmtpFile = Join-Path $script:CredDir "smtp.json"

# The events that can be sent, in the order the dialog lists them.
$script:NotifyEvents = @('PatchWindow', 'Halt', 'Install', 'Reboot')

function New-SmtpConfig {
    [PSCustomObject]@{
        Enabled  = $false
        Server   = ''
        Port     = 25
        UseSsl   = $false
        From     = ''
        To       = @()
        AuthUser = ''            # empty means the relay is used anonymously
        Password = $null         # SecureString, only when AuthUser is set
        Events   = @{ PatchWindow = $true; Halt = $true; Install = $false; Reboot = $false }
    }
}

$script:Smtp = New-SmtpConfig

# Pure, so the rules can be argued with in the tests rather than at 2 a.m.
function Test-SmtpConfig {
    param($Config)

    $problems = New-Object System.Collections.Generic.List[string]
    if (-not $Config) {
        return [PSCustomObject]@{ Ok = $false; Problems = @('there is no configuration at all') }
    }
    if (-not "$($Config.Server)".Trim()) { $problems.Add("the SMTP server is empty") | Out-Null }

    $port = 0
    if (-not [int]::TryParse("$($Config.Port)", [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
        $problems.Add("'$($Config.Port)' is not a port number") | Out-Null
    }
    # Deliberately not a full RFC check: it only has to catch a typo that the
    # relay would reject anyway, such as a missing @ or a name with a space.
    $looksLikeAddress = { param($a) "$a" -match '^[^@\s,;]+@[^@\s,;]+\.[^@\s,;]+$' }
    if (-not (& $looksLikeAddress $Config.From)) {
        $problems.Add("'$($Config.From)' is not an email address") | Out-Null
    }
    $to = @(@($Config.To) | Where-Object { "$_".Trim() })
    if ($to.Count -eq 0) {
        $problems.Add("there is no recipient") | Out-Null
    } else {
        foreach ($a in $to) {
            if (-not (& $looksLikeAddress $a)) { $problems.Add("'$a' is not an email address") | Out-Null }
        }
    }
    # Anonymous is a normal way to use an internal relay; half-filled
    # credentials are not.
    if ("$($Config.AuthUser)".Trim() -and -not $Config.Password) {
        $problems.Add("a user name is set but no password") | Out-Null
    }
    return [PSCustomObject]@{ Ok = ($problems.Count -eq 0); Problems = [string[]]$problems.ToArray() }
}

# Splits what the dialog takes as one line into recipients.
function ConvertTo-Recipients {
    param([string]$Text)
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($part in ("$Text" -split '[,;]')) {
        $a = $part.Trim()
        if ($a -and -not $out.Contains($a)) { $out.Add($a) | Out-Null }
    }
    return ,@($out.ToArray())
}

function Save-SmtpConfig {
    try {
        if (-not (Test-Path -LiteralPath $script:CredDir)) {
            New-Item -ItemType Directory -Path $script:CredDir -Force | Out-Null
        }
        $c = $script:Smtp
        # Same DPAPI treatment as the server credentials: the blob is worthless
        # to another Windows account and on another machine.
        $secret = if ($c.Password) { $c.Password | ConvertFrom-SecureString } else { '' }
        ConvertTo-Json -Depth 3 -InputObject @{
            Enabled  = [bool]$c.Enabled
            Server   = "$($c.Server)"
            Port     = [int]$c.Port
            UseSsl   = [bool]$c.UseSsl
            From     = "$($c.From)"
            To       = @($c.To)
            AuthUser = "$($c.AuthUser)"
            Password = $secret
            Events   = @{
                PatchWindow = [bool]$c.Events.PatchWindow
                Halt        = [bool]$c.Events.Halt
                Install     = [bool]$c.Events.Install
                Reboot      = [bool]$c.Events.Reboot
            }
        } | Set-Content -Path $script:SmtpFile -Encoding UTF8 -Force
    } catch {
        Write-Log "Could not save the email settings: $($_.Exception.Message)" "WARN"
    }
}

function Load-SmtpConfig {
    $script:Smtp = New-SmtpConfig
    if (-not (Test-Path -LiteralPath $script:SmtpFile)) { return $script:Smtp }
    try {
        $raw = Get-Content -LiteralPath $script:SmtpFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $c = New-SmtpConfig
        $c.Enabled  = [bool]$raw.Enabled
        $c.Server   = "$($raw.Server)"
        $c.Port     = if ($raw.Port) { [int]$raw.Port } else { 25 }
        $c.UseSsl   = [bool]$raw.UseSsl
        $c.From     = "$($raw.From)"
        $c.To       = @(@($raw.To) | Where-Object { "$_".Trim() } | ForEach-Object { "$_" })
        $c.AuthUser = "$($raw.AuthUser)"
        if ("$($raw.Password)") {
            try {
                $c.Password = ConvertTo-SecureString "$($raw.Password)" -ErrorAction Stop
            } catch {
                # Written by another account, or copied from another machine.
                Write-Log "The saved SMTP password could not be decrypted - set it again in Email..." "WARN"
                $c.AuthUser = ''
            }
        }
        foreach ($e in $script:NotifyEvents) {
            if ($null -ne $raw.Events.$e) { $c.Events[$e] = [bool]$raw.Events.$e }
        }
        $script:Smtp = $c
        if ($c.Enabled) {
            Write-Log "Email notifications are on: $($c.Server):$($c.Port) -> $(@($c.To) -join ', ')"
        }
    } catch {
        Write-Log "The email settings could not be read and were ignored: $($_.Exception.Message)" "WARN"
        $script:Smtp = New-SmtpConfig
    }
    return $script:Smtp
}

function Test-NotificationEvent {
    param([string]$Event, $Config = $script:Smtp)
    if (-not $Config -or -not $Config.Enabled) { return $false }
    if (-not (Test-SmtpConfig -Config $Config).Ok) { return $false }
    return [bool]$Config.Events[$Event]
}

# Subject and body, kept pure so the tests can read what an operator would.
function New-NotificationMessage {
    param(
        [string]$Event,
        [string]$Summary,
        [string[]]$Lines = @(),
        [string]$Computer = $env:COMPUTERNAME,
        [datetime]$Now = (Get-Date)
    )
    # A subject that has to be readable on a phone, without opening it.
    $subject = "[SPT] $Summary"
    if ($subject.Length -gt 150) { $subject = $subject.Substring(0, 147) + "..." }

    $body = New-Object System.Collections.Generic.List[string]
    $body.Add($Summary) | Out-Null
    if ($Lines.Count -gt 0) {
        $body.Add("") | Out-Null
        foreach ($l in $Lines) { $body.Add($l) | Out-Null }
    }
    $body.Add("") | Out-Null
    $body.Add("--") | Out-Null
    $body.Add("Server Patch Tool on $Computer, $($Now.ToString('yyyy-MM-dd HH:mm:ss'))") | Out-Null
    $body.Add("Event: $Event. The full log is in logs\ServerPatchTool_$($Now.ToString('yyyyMMdd')).log on that computer.") | Out-Null

    return [PSCustomObject]@{ Subject = $subject; Body = ($body -join "`r`n") }
}

# Runs in a runspace: a relay that does not answer costs a 30-second timeout,
# and on the UI thread that is a frozen window.
$script:SmtpSendScript = {
    param([string]$Server, [int]$Port, [bool]$UseSsl, [string]$From, [string[]]$To,
          [PSCredential]$Credential, [string]$Subject, [string]$Body)
    try {
        # Relays that still accept TLS 1.0 are getting rare, and .NET 4.x on
        # Windows Server does not pick 1.2 on its own.
        [Net.ServicePointManager]::SecurityProtocol =
            [Net.SecurityProtocolType]::Tls12 -bor [Net.ServicePointManager]::SecurityProtocol

        $client = New-Object System.Net.Mail.SmtpClient($Server, $Port)
        $client.EnableSsl = $UseSsl
        $client.Timeout   = 30000
        if ($Credential) {
            $client.UseDefaultCredentials = $false
            $client.Credentials = New-Object System.Net.NetworkCredential(
                $Credential.UserName, $Credential.GetNetworkCredential().Password)
        }
        $msg = New-Object System.Net.Mail.MailMessage
        $msg.From = New-Object System.Net.Mail.MailAddress($From)
        foreach ($a in $To) { $msg.To.Add($a) }
        $msg.Subject = $Subject
        $msg.Body    = $Body
        try {
            $client.Send($msg)
        } finally {
            $msg.Dispose()
            $client.Dispose()
        }
        return [PSCustomObject]@{ Success = $true; Error = $null }
    } catch {
        # The inner exception is where the useful part lives: "5.7.1 Client was
        # not authenticated" rather than "Failure sending mail".
        $text = $_.Exception.Message
        if ($_.Exception.InnerException) { $text += " - $($_.Exception.InnerException.Message)" }
        return [PSCustomObject]@{ Success = $false; Error = $text }
    }
}

function Get-SmtpCredential {
    param($Config = $script:Smtp)
    if (-not "$($Config.AuthUser)".Trim() -or -not $Config.Password) { return $null }
    return (New-Object System.Management.Automation.PSCredential($Config.AuthUser, $Config.Password))
}

# Fire-and-forget. Returns $true when a message was handed to a job, so the
# tests can tell "sent" from "not configured for this event".
function Send-Notification {
    param([string]$Event, [string]$Summary, [string[]]$Lines = @())

    if (-not (Test-NotificationEvent -Event $Event)) { return $false }

    $c   = $script:Smtp
    $msg = New-NotificationMessage -Event $Event -Summary $Summary -Lines $Lines
    Start-AsyncJob -ScriptBlock $script:SmtpSendScript `
                   -Arguments @($c.Server, [int]$c.Port, [bool]$c.UseSsl, $c.From, [string[]]@($c.To),
                                (Get-SmtpCredential), $msg.Subject, $msg.Body) `
                   -OnComplete {
        param($result)
        Complete-Notification -Result ($result | Select-Object -First 1) -What "notification"
    }.GetNewClosure()
    return $true
}

# -- Watching a run started by hand -------------------------------------------
# A parallel batch has no single completion point: every server finishes on its
# own. So the run is watched the way the patch window is - by the job timer,
# until nothing in the batch is busy any more. A list, because a second run may
# be started while the first is going, and each owes its own report.
$script:BatchWatches = @()

# Statuses that would make an operator look at that server in the morning.
$script:AttentionStatuses = @("Error", "Blocked", "Offline", "Partially Online", "Cancelled",
                              "Completed with errors", "Still installing", "Reboot issued",
                              "Rebooting (unmonitored)", "Interrupted")

# Statuses that mean the run is not over yet. Deliberately not
# $script:PatchWindowBusy: that one counts "Still installing" as busy, because
# the window must not reboot a server mid-install. Here it is the opposite - an
# install that ran past its limit is the result, and the report that says so
# must not be the one thing the timeout suppresses.
$script:BatchWatchBusy = @("Scanning...", "Checking...", "Installing...", "Rebooting...")

# Why somebody should look at this server, or "" when nobody has to. The failed
# install counts whatever the status says by now: the scan that follows it only
# ever reports "Available".
function Get-AttentionText {
    param($Entry)
    $detail = if     ($Entry.Status -in $script:AttentionStatuses) { "$($Entry.Details)" }
              elseif ($Entry.InstallIssue)                         { "$($Entry.InstallIssue)" }
              else                                                 { return "" }
    if ($detail.Length -gt 200) { $detail = $detail.Substring(0, 200) + "..." }
    return "$($Entry.Status)$(if ($detail) { " - $detail" })"
}

function Start-BatchWatch {
    param([string]$Kind, [string]$Label, [string[]]$Servers)
    # Nothing to report to: do not carry state nobody reads.
    if (-not (Test-NotificationEvent -Event $Kind)) { return $false }
    $script:BatchWatches += [PSCustomObject]@{
        Kind    = $Kind
        Label   = $Label
        Servers = [string[]]@($Servers)
    }
    return $true
}

# What the email says about a finished run. Reads the grid, which is the only
# place the result of a run exists.
function Get-BatchReport {
    param([string]$Kind, [string]$Label, [string[]]$Servers)

    $attention = New-Object System.Collections.Generic.List[string]
    $awaiting  = New-Object System.Collections.Generic.List[string]
    foreach ($name in @($Servers)) {
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $name } | Select-Object -First 1
        if (-not $entry) {
            $attention.Add("$name : no longer in the server list") | Out-Null
            continue
        }
        $why = Get-AttentionText -Entry $entry
        if ($why) {
            $attention.Add("$name : $why") | Out-Null
        } elseif ($entry.RebootRequired -eq "Yes") {
            $awaiting.Add($name) | Out-Null
        }
    }

    $n = @($Servers).Count
    $summary = "$Label finished: $n server(s), $($attention.Count) need attention"
    if ($Kind -eq 'Install') { $summary += ", $($awaiting.Count) awaiting a reboot" }

    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($a in $attention) { $lines.Add("needs attention - $a") | Out-Null }
    if ($awaiting.Count -gt 0) { $lines.Add("awaiting a reboot: $(@($awaiting) -join ', ')") | Out-Null }

    return [PSCustomObject]@{ Summary = $summary; Lines = [string[]]$lines.ToArray() }
}

# Driven by the job timer, like Step-PatchWindow.
function Step-BatchWatch {
    if ($script:BatchWatches.Count -eq 0) { return $false }
    # A queue still holding servers means the run has not finished, even when
    # nothing is busy at this instant - between two servers, briefly, nothing is.
    if ($script:SequentialQueue.Count -gt 0 -or $script:RebootQueue.Count -gt 0) { return $false }
    # A monitor or a confirming scan still out may belong to any of the runs, so
    # runs that overlap are reported together, once the last of them is over.
    if ($script:ActiveJobs.Count -gt 0) { return $false }
    foreach ($name in $script:BatchWatches.Servers) {
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $name } | Select-Object -First 1
        if ($entry -and $entry.Status -in $script:BatchWatchBusy) { return $false }
    }

    $finished = $script:BatchWatches
    $script:BatchWatches = @()
    $sent = $false
    foreach ($w in $finished) {
        $report = Get-BatchReport -Kind $w.Kind -Label $w.Label -Servers $w.Servers
        Write-Log "$($report.Summary)"
        if (Send-Notification -Event $w.Kind -Summary $report.Summary -Lines $report.Lines) { $sent = $true }
    }
    return $sent
}

function Complete-Notification {
    param($Result, [string]$What = "notification")
    if ($Result -and $Result.Success) {
        Write-Log "Email $What sent to $(@($script:Smtp.To) -join ', ')"
        return $true
    }
    $why = if ($Result -and $Result.Error) { $Result.Error } else { "the send job returned nothing" }
    # Never an ERROR: the run it reports on was fine, only the postman failed.
    Write-Log "Email $What could not be sent: $why" "WARN"
    return $false
}
# -- Patch window -------------------------------------------------------------
# The routine this automates: the day before, scan and install in parallel; on
# the night, reboot one server at a time. The first half starts straight away.
# The second is held by the job timer until the chosen time, so the tool has to
# stay open until then - a locked screen is fine, a logged-off session is not.
#
# Phases: Scanning -> Installing -> Waiting -> Rebooting. A plan made without
# the scan-and-install step starts at Waiting. Reaching the reboot time moves
# any phase on to Rebooting; servers still busy at that point are skipped.
# A reboot time that went by while this computer slept leads to Overdue
# instead, which does nothing until the operator answers.
$script:PatchWindow     = $null
$script:PatchWindowFile = Join-Path $script:CredDir "patch-window.json"

# Statuses that mean a server is in the middle of something and must not be
# rebooted underneath it.
$script:PatchWindowBusy = @("Scanning...", "Checking...", "Installing...", "Still installing", "Rebooting...")

# How long the tool may have been away from a reboot that was due before it has
# to ask, in minutes.
$script:PatchWindowGrace = 10

# Holds off idle sleep for this process. The state belongs to the calling
# thread and Windows drops it when the thread ends, so nothing outlives the
# tool. Closing a lid or choosing Sleep still works - that is what the check in
# Step-PatchWindow is for.
function Set-KeepAwake {
    param([bool]$On)
    if (-not ('SptPower' -as [type])) {
        Add-Type -TypeDefinition 'public static class SptPower { [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags); }'
    }
    # ES_CONTINUOUS, with or without ES_SYSTEM_REQUIRED.
    $flags = if ($On) { [uint32]2147483649 } else { [uint32]2147483648 }
    if ([SptPower]::SetThreadExecutionState($flags) -eq 0) { throw "Windows refused the request" }
}

# Called wherever the plan is set or dropped.
$script:KeepAwake = $false
function Sync-KeepAwake {
    $want = [bool]$script:PatchWindow
    if ($want -eq $script:KeepAwake) { return }
    $script:KeepAwake = $want
    try { Set-KeepAwake -On $want } catch {
        if ($want) { Write-Log "Could not keep this computer awake for the patch window: $($_.Exception.Message). Check its sleep settings." "WARN" }
    }
}

# Validates what the dialog collected and turns it into a plan. Pure, so the
# rules can be tested without a window.
function New-PatchWindowPlan {
    # -Mode is what to do now, before the reboot time:
    #   ScanInstall - the usual: scan, then install in parallel.
    #   ScanOnly    - the updates were put on by hand outside this tool; the
    #                 scan is still needed, because it is what tells the window
    #                 which servers Windows is waiting to restart.
    #   None        - nothing now; the grid already says who needs a reboot.
    param(
        [datetime]$Day,
        [string]$TimeText,
        [string[]]$Servers,
        [ValidateSet('ScanInstall', 'ScanOnly', 'None')]
        [string]$Mode = 'ScanInstall',
        [datetime]$Now = (Get-Date)
    )
    $fail = { param($Why) [PSCustomObject]@{ Ok = $false; Error = $Why; Plan = $null } }

    $time = [datetime]::MinValue
    $formats = [string[]]@('H:mm', 'HH:mm', 'H.mm', 'HH.mm')
    if (-not [datetime]::TryParseExact("$TimeText".Trim(), $formats,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::None, [ref]$time)) {
        return (& $fail "'$TimeText' is not a time. Use 24-hour HH:mm, for example 02:00.")
    }
    $at = $Day.Date.Add($time.TimeOfDay)
    if ($at -le $Now) {
        return (& $fail "The reboot time $($at.ToString('dd.MM HH:mm')) has already passed.")
    }

    # Order is the whole point of the list, so it is kept exactly; a name that
    # appears twice is only rebooted once.
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($s in @($Servers)) {
        if ($s -and -not $list.Contains($s)) { $list.Add($s) | Out-Null }
    }
    if ($list.Count -eq 0) {
        return (& $fail "No servers are included.")
    }

    $plan = [PSCustomObject]@{
        RebootAt   = $at
        Servers    = [string[]]$list.ToArray()
        Mode       = $Mode
        Phase      = if ($Mode -eq 'None') { 'Waiting' } else { 'Scanning' }
        CreatedAt  = $Now
        Queued     = @()
        # Filled in when the reboots start; see Start-PatchWindowReboot.
        Skipped    = @()
        WaitLogged = $false
        LastSeen   = $null       # when Step-PatchWindow last looked at it
    }
    return [PSCustomObject]@{ Ok = $true; Error = $null; Plan = $plan }
}

# Which of the plan's servers to reboot, in the plan's order. Decided at the
# reboot time rather than when planning, because the install in between is what
# decides it.
function Get-PatchWindowRebootList {
    param([string[]]$Servers)

    $reboot  = New-Object System.Collections.Generic.List[string]
    $skipped = New-Object System.Collections.Generic.List[PSObject]
    foreach ($name in @($Servers)) {
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $name } | Select-Object -First 1
        $why = $null
        if (-not $entry) {
            $why = "no longer in the server list"
        } elseif ($entry.Status -in $script:PatchWindowBusy) {
            $why = "still busy ($($entry.Status))"
        } elseif ($entry.RebootRequired -ne "Yes") {
            $why = "no reboot needed"
        }
        if ($why) {
            $skipped.Add([PSCustomObject]@{ ServerName = $name; Reason = $why }) | Out-Null
        } else {
            $reboot.Add($name) | Out-Null
        }
    }
    return [PSCustomObject]@{
        Reboot  = [string[]]$reboot.ToArray()
        Skipped = [PSObject[]]$skipped.ToArray()
    }
}

function Test-PatchWindowBusy {
    param([string[]]$Statuses)
    $pw = $script:PatchWindow
    if (-not $pw) { return $false }
    foreach ($name in $pw.Servers) {
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $name } | Select-Object -First 1
        if ($entry -and $entry.Status -in $Statuses) { return $true }
    }
    return $false
}

# "in 3 h 12 min". Pure, for the banner and the tests.
function Format-PatchWindowCountdown {
    param([TimeSpan]$Left)
    if ($Left.TotalMinutes -lt 1) { return "in under a minute" }
    if ($Left.TotalDays -ge 1)    { return "in $([int][Math]::Floor($Left.TotalDays)) d $($Left.Hours) h" }
    if ($Left.TotalHours -ge 1)   { return "in $([int][Math]::Floor($Left.TotalHours)) h $($Left.Minutes) min" }
    return "in $([int][Math]::Ceiling($Left.TotalMinutes)) min"
}

function Get-PatchWindowBannerText {
    param($Window, [datetime]$Now = (Get-Date))
    if (-not $Window) { return "" }
    $n = @($Window.Servers).Count
    if ($Window.Phase -eq 'Rebooting') {
        return "Patch window: sequential reboot in progress ($(@($Window.Queued).Count) server(s))"
    }
    if ($Window.Phase -eq 'Overdue') {
        return "Patch window: missed the reboot time $($Window.RebootAt.ToString('ddd dd.MM HH:mm')) - waiting for your answer"
    }
    $doing = switch ($Window.Phase) {
        'Scanning'   { "scanning" }
        'Installing' { "installing" }
        default      { "waiting" }
    }
    $left = Format-PatchWindowCountdown -Left ($Window.RebootAt - $Now)
    # Once the install is over, the count that matters is how many will
    # actually go down - the same rule the reboot itself will apply.
    $count = if ($Window.Phase -eq 'Waiting') {
        $need = @((Get-PatchWindowRebootList -Servers $Window.Servers).Reboot).Count
        "$need of $n need a reboot"
    } else { "$n server(s)" }
    return "Patch window: $doing - reboot $($Window.RebootAt.ToString('ddd dd.MM HH:mm')) ($left), $count"
}

function Update-PatchWindowBanner {
    param([datetime]$Now = (Get-Date))
    $pw   = $script:PatchWindow
    $text = Get-PatchWindowBannerText -Window $pw -Now $Now
    if ($ui.txtPatchWindow.Text -ne $text) { $ui.txtPatchWindow.Text = $text }
    $ui.pnlPatchWindow.Visibility = if ($pw) { "Visible" } else { "Collapsed" }
    # Once the reboots have begun, Stop is the control that ends them.
    $ui.btnCancelPatchWindow.IsEnabled = [bool]($pw -and $pw.Phase -ne 'Rebooting')
}

# What the operator is asked to confirm. Spelled out in full, order included,
# because this is the last look anyone takes before the night.
function Get-PatchWindowSummary {
    param($Plan)
    $n     = @($Plan.Servers).Count
    $lines = New-Object System.Collections.Generic.List[string]
    switch ($Plan.Mode) {
        'ScanInstall' { $lines.Add("Now: scan the $n server(s) below, then install updates on them in parallel.") | Out-Null }
        'ScanOnly'    { $lines.Add("Now: scan the $n server(s) below, to see which of them Windows is waiting to restart. Nothing is installed.") | Out-Null }
        default       { $lines.Add("Nothing is started now - the reboot uses what the grid already says.") | Out-Null }
    }
    $lines.Add("") | Out-Null
    $lines.Add("At $($Plan.RebootAt.ToString('dddd dd.MM.yyyy HH:mm')): reboot one by one, in this order, the ones that need a reboot by then:") | Out-Null
    $shown = [Math]::Min($n, 25)
    for ($i = 0; $i -lt $shown; $i++) { $lines.Add("  $($i + 1). $($Plan.Servers[$i])") | Out-Null }
    if ($n -gt $shown) { $lines.Add("  ... and $($n - $shown) more") | Out-Null }
    $lines.Add("") | Out-Null
    $lines.Add("After each reboot the server is scanned before the next one goes down. A server that fails to reboot or come back is logged and the queue moves on.") | Out-Null
    $lines.Add("") | Out-Null
    $lines.Add("Keep this window open until then. Locking the screen is fine; logging off or closing the tool stops the plan.") | Out-Null
    return ($lines -join "`n")
}

function Save-PatchWindow {
    $pw = $script:PatchWindow
    try {
        if (-not $pw) {
            if (Test-Path -LiteralPath $script:PatchWindowFile) {
                Remove-Item -LiteralPath $script:PatchWindowFile -Force -ErrorAction SilentlyContinue
            }
            return
        }
        if (-not (Test-Path -LiteralPath $script:CredDir)) {
            New-Item -ItemType Directory -Path $script:CredDir -Force | Out-Null
        }
        # Dates as round-trip text: Windows PowerShell's JSON has no date type,
        # and a local time written without its offset reads back ambiguous.
        ConvertTo-Json -Depth 3 -InputObject @{
            RebootAt  = $pw.RebootAt.ToString('o')
            Servers   = @($pw.Servers)
            Mode      = $pw.Mode
            Phase     = $pw.Phase
            CreatedAt = $pw.CreatedAt.ToString('o')
        } | Set-Content -Path $script:PatchWindowFile -Encoding UTF8 -Force
    } catch {
        Write-Log "Could not save the patch window: $($_.Exception.Message)" "WARN"
    }
}

# The plan saved by an earlier session, or $null. Whatever it had running died
# with that session; a plan that scanned comes back ready to scan again, any
# other comes back waiting for its reboot time.
function Read-PatchWindow {
    if (-not (Test-Path -LiteralPath $script:PatchWindowFile)) { return $null }
    try {
        $raw = Get-Content -LiteralPath $script:PatchWindowFile -Raw -Encoding UTF8 | ConvertFrom-Json
        # Only a time that says it is UTC is converted. ToLocalTime() treats a
        # time with no zone as UTC too, and would move a plan made on this
        # clock by the local offset - five hours here.
        $toDate = { param($v)
            $d = if ($v -is [datetime]) { $v } else {
                [datetime]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture,
                                  [Globalization.DateTimeStyles]::RoundtripKind) }
            if ($d.Kind -eq [DateTimeKind]::Utc) { $d.ToLocalTime() } else { $d } }
        $servers = @(@($raw.Servers) | Where-Object { $_ } | ForEach-Object { [string]$_ })
        if ($servers.Count -eq 0) { throw "it lists no servers" }
        # A restored plan never installs - that decision belongs to the session
        # that is gone. A plan that scanned, though, is restored as a scan: the
        # grid it would otherwise trust is as old as the session that closed,
        # and on servers patched by hand in between it is simply wrong.
        $mode = if ("$($raw.Mode)" -in @('ScanOnly', 'ScanInstall')) { 'ScanOnly' } else { 'None' }
        return [PSCustomObject]@{
            RebootAt   = (& $toDate $raw.RebootAt)
            Servers    = [string[]]$servers
            Mode       = $mode
            Phase      = if ($mode -eq 'ScanOnly') { 'Scanning' } else { 'Waiting' }
            CreatedAt  = (& $toDate $raw.CreatedAt)
            Queued     = @()
            Skipped    = @()
            WaitLogged = $false
            LastSeen   = $null
        }
    } catch {
        Write-Log "The saved patch window could not be read and was ignored: $($_.Exception.Message)" "WARN"
        return $null
    }
}

function Clear-PatchWindow {
    param([string]$Reason = "Cancelled by user")
    if (-not $script:PatchWindow) { return }
    $at = $script:PatchWindow.RebootAt.ToString('dd.MM HH:mm')
    $script:PatchWindow = $null
    Sync-KeepAwake
    Save-PatchWindow
    Update-PatchWindowBanner
    Write-Log "Patch window for $at cancelled: $Reason" "WARN"
}

function Start-PatchWindow {
    param($Plan, [switch]$Restored)
    $script:PatchWindow = $Plan
    Sync-KeepAwake
    Save-PatchWindow
    $what = if ($Restored) { "restored" } else { "set" }
    Write-Log "Patch window ${what}: sequential reboot at $($Plan.RebootAt.ToString('dd.MM.yyyy HH:mm')) - order: $(@($Plan.Servers) -join ', ')"

    if ($Plan.Mode -ne 'None') {
        $count = @($Plan.Servers).Count
        $why   = if ($Plan.Mode -eq 'ScanOnly') { "to see which ones need a reboot" } else { "before the install" }
        Sync-RunspacePool
        Start-ProgressBatch -Total $count
        Update-StatusBar "Patch window: scanning $count server(s)..."
        Write-Log "Patch window: scanning $count server(s) $why"
        foreach ($name in $Plan.Servers) { Invoke-ScanServer -ServerName $name }
    }
    Update-PatchWindowBanner
}

function Start-PatchWindowInstall {
    $pw = $script:PatchWindow
    $pw.Phase = 'Installing'
    Save-PatchWindow

    $targets = @($pw.Servers | Where-Object {
        $name  = $_
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $name } | Select-Object -First 1
        $entry -and $entry.Status -like "Available*"
    })
    if ($targets.Count -eq 0) {
        Write-Log "Patch window: scan finished - nothing to install"
        return
    }
    Sync-RunspacePool
    Start-ProgressBatch -Total $targets.Count
    Update-StatusBar "Patch window: installing on $($targets.Count) server(s) in parallel..."
    Write-Log "Patch window: scan finished - installing on $($targets.Count) server(s) in parallel"
    foreach ($name in $targets) { Invoke-InstallServer -ServerName $name }
}

function Start-PatchWindowReboot {
    $pw = $script:PatchWindow

    # A run started by hand is not cut short. The reboot waits for it, and says
    # so once rather than on every tick.
    if ($script:SequentialRunning -or $script:RebootQueueRunning) {
        if (-not $pw.WaitLogged) {
            Write-Log "Patch window: reboot time reached, but a sequential run is still going - waiting for it to finish" "WARN"
            $pw.WaitLogged = $true
        }
        return
    }

    $pick = Get-PatchWindowRebootList -Servers $pw.Servers
    $pw.Queued  = $pick.Reboot
    $pw.Skipped = $pick.Skipped
    $pw.Phase   = 'Rebooting'
    Save-PatchWindow

    foreach ($s in $pick.Skipped) {
        Write-Log "Patch window: not rebooting $($s.ServerName) - $($s.Reason)"
    }
    if ($pick.Reboot.Count -eq 0) {
        Write-Log "Patch window: reboot time reached - no server needs a reboot"
        Complete-PatchWindow
        return
    }

    Sync-RunspacePool
    Start-ProgressBatch -Total $pick.Reboot.Count
    $script:RebootQueue.Clear()
    foreach ($name in $pick.Reboot) { $script:RebootQueue.Enqueue($name) }
    $script:RebootQueueRunning = $true
    $script:RebootVerifyScan   = $true

    Write-Log "Patch window: starting sequential reboot of $($pick.Reboot.Count) server(s): $($pick.Reboot -join ', ')"
    $first = $script:RebootQueue.Dequeue()
    Update-StatusBar "Rebooting $first... ($($script:RebootQueue.Count) remaining in queue)"
    Invoke-RebootServerSequential -ServerName $first
}

# The morning report. A server counts as clean only when its post-reboot scan
# says so; anything else - still pending updates, offline, a failed scan - is
# listed with what the grid says about it.
function Complete-PatchWindow {
    $pw = $script:PatchWindow
    if (-not $pw) { return }

    $clean     = @()
    $attention = @()
    foreach ($name in @($pw.Queued)) {
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $name } | Select-Object -First 1
        if ($entry -and $entry.Status -eq "Up to date" -and $entry.RebootRequired -eq "No") {
            $clean += $name
        } else {
            $state  = if ($entry) { $entry.Status } else { "no longer in the list" }
            $detail = if ($entry -and $entry.Details) { [string]$entry.Details } else { "" }
            if ($detail.Length -gt 200) { $detail = $detail.Substring(0, 200) + "..." }
            $attention += "$name : $state$(if ($detail) { " - $detail" })"
        }
    }
    # Not rebooted is not the same as fine: an install that failed without
    # asking for a reboot lands here as "no reboot needed".
    foreach ($s in @($pw.Skipped)) {
        $entry = $script:ServerData | Where-Object { $_.ServerName -eq $s.ServerName } | Select-Object -First 1
        $why   = if ($entry) { Get-AttentionText -Entry $entry } else { "" }
        if ($why) { $attention += "$($s.ServerName) : $why" }
    }

    $summary = "Patch window finished: $(@($pw.Queued).Count) rebooted, $($clean.Count) clean, $($attention.Count) need attention, $(@($pw.Skipped).Count) skipped"
    Write-Log $summary $(if ($attention.Count -gt 0) { "WARN" } else { "INFO" })
    foreach ($a in $attention) { Write-Log "  needs attention - $a" "WARN" }
    foreach ($s in @($pw.Skipped)) { Write-Log "  skipped - $($s.ServerName) : $($s.Reason)" }
    Update-StatusBar $summary

    # The whole point of a night window is that nobody is watching it.
    $mailLines = @(
        @($attention | ForEach-Object { "needs attention - $_" }) +
        @($pw.Skipped | ForEach-Object { "skipped - $($_.ServerName) : $($_.Reason)" })
    )
    Send-Notification -Event 'PatchWindow' -Summary $summary -Lines $mailLines | Out-Null

    $script:PatchWindow = $null
    Sync-KeepAwake
    Save-PatchWindow
    Save-ServerList
    Update-PatchWindowBanner
}

# The reboot time went by while nothing here was running - the computer slept,
# or the window was stuck. By now it may be the middle of the working day, so
# the plan is held until somebody says what to do with it.
function Suspend-PatchWindow {
    param([datetime]$Now = (Get-Date))
    $pw = $script:PatchWindow
    $pw.Phase = 'Overdue'
    $summary = "Patch window held: the reboot due at $($pw.RebootAt.ToString('dd.MM HH:mm')) was missed, no server was rebooted"
    Write-Log "$summary. This computer was asleep or not responding; it is now $($Now.ToString('dd.MM HH:mm')) - waiting for an answer" "WARN"
    Send-Notification -Event 'PatchWindow' -Summary $summary -Lines @(
        "The tool is asking on screen whether to start the reboots now or drop the plan.") | Out-Null
    Show-LatePatchWindowPrompt
}

# Queued rather than shown on the spot: this is called from the job timer, and
# a message box opened inside a tick stops the timer until it is answered.
function Show-LatePatchWindowPrompt {
    $window.Dispatcher.BeginInvoke([action]{
        try { Read-LatePatchWindowAnswer } catch { Write-Log "Patch window: $($_.Exception.Message)" "ERROR" }
    }) | Out-Null
}

function Read-LatePatchWindowAnswer {
    $pw = $script:PatchWindow
    if (-not $pw -or $pw.Phase -ne 'Overdue') { return }
    $text = "The patch window reboot was due at $($pw.RebootAt.ToString('dd.MM.yyyy HH:mm')), but this computer was asleep or not responding then. Nothing has been rebooted.`n`n" +
            "Servers, in order:`n$(@($pw.Servers) -join ', ')`n`n" +
            "Yes starts rebooting the servers that need it IMMEDIATELY, one by one.`n`nNo drops the plan (the default)."
    $answer = [System.Windows.MessageBox]::Show($window, $text, "Patch Window Missed",
        [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning,
        [System.Windows.MessageBoxResult]::No)
    Complete-LatePatchWindow -Plan $pw -StartNow ($answer -eq "Yes")
}

function Complete-LatePatchWindow {
    param($Plan, [bool]$StartNow, [datetime]$Now = (Get-Date))
    # The answer belongs to the plan it was asked about, not to whatever is
    # armed by the time it arrives.
    if (-not [object]::ReferenceEquals($Plan, $script:PatchWindow) -or $Plan.Phase -ne 'Overdue') { return }
    if ($StartNow) {
        Write-Log "Patch window: starting late, as confirmed"
        $Plan.LastSeen = $Now
        $Plan.Phase    = 'Waiting'
    } else {
        Clear-PatchWindow -Reason "the reboot time was missed"
    }
}

# Driven by the job timer.
function Step-PatchWindow {
    param([datetime]$Now = (Get-Date))
    $pw = $script:PatchWindow
    if (-not $pw) { return }

    # Time without a look at the plan, counted from when the reboot was due -
    # not how late it is: waiting for a run started by hand is a good reason to
    # be late, and the timer keeps ticking through that.
    $since = if ($pw.LastSeen -and $pw.LastSeen -gt $pw.RebootAt) { $pw.LastSeen } else { $pw.RebootAt }
    $away  = ($Now - $since).TotalMinutes
    $pw.LastSeen = $Now

    if ($pw.Phase -notin @('Rebooting', 'Overdue')) {
        if ($Now -ge $pw.RebootAt) {
            if ($away -gt $script:PatchWindowGrace) { Suspend-PatchWindow -Now $Now } else { Start-PatchWindowReboot }
        } elseif ($pw.Phase -eq 'Scanning') {
            if (-not (Test-PatchWindowBusy -Statuses @("Scanning..."))) {
                if ($pw.Mode -eq 'ScanOnly') {
                    # Nothing to install: the updates went on outside this tool,
                    # and the scan has just established who is waiting to restart.
                    $pw.Phase = 'Waiting'
                    Save-PatchWindow
                    $need = @((Get-PatchWindowRebootList -Servers $pw.Servers).Reboot).Count
                    Write-Log "Patch window: scan finished - $need server(s) need a reboot; sequential reboot at $($pw.RebootAt.ToString('dd.MM HH:mm'))"
                    Update-StatusBar "Patch window: scan finished - waiting for $($pw.RebootAt.ToString('dd.MM HH:mm'))"
                } else {
                    Start-PatchWindowInstall
                }
            }
        } elseif ($pw.Phase -eq 'Installing') {
            # Scanning counts too: a clean install is confirmed by a rescan.
            if (-not (Test-PatchWindowBusy -Statuses @("Checking...", "Installing...", "Scanning..."))) {
                $pw.Phase = 'Waiting'
                Save-PatchWindow
                $need = @((Get-PatchWindowRebootList -Servers $pw.Servers).Reboot).Count
                Write-Log "Patch window: install finished - $need server(s) need a reboot; sequential reboot at $($pw.RebootAt.ToString('dd.MM HH:mm'))"
                Update-StatusBar "Patch window: install finished - waiting for $($pw.RebootAt.ToString('dd.MM HH:mm'))"
            }
        }
    }
    Update-PatchWindowBanner -Now $Now
}

# Offered once at start-up when an earlier session left a plan behind.
function Resume-PatchWindow {
    $saved = Read-PatchWindow
    if (-not $saved) { return }

    $when = $saved.RebootAt.ToString('dd.MM.yyyy HH:mm')
    $list = @($saved.Servers) -join ', '
    $overdue = $saved.RebootAt -le (Get-Date)
    if (-not $overdue) {
        # A plan that scanned is scanned again on restore: the grid is as old as
        # the session that closed, and a server patched by hand since then would
        # otherwise read "no reboot needed" and be skipped.
        $rescan  = if ($saved.Mode -eq 'ScanOnly') { "`n`nThe servers are scanned again now, so one patched since the tool closed is not missed. Nothing is installed." } else { "" }
        $text    = "A patch window was scheduled before the tool was closed:`n`nSequential reboot at $when of those that need it, in this order:`n$list$rescan`n`nRestore it?`n`nNo discards it."
        $icon    = [System.Windows.MessageBoxImage]::Question
        $default = [System.Windows.MessageBoxResult]::Yes
    } else {
        # Yes here takes production servers down there and then, very likely in
        # working hours - so it is never what a reflexive Enter does.
        $text    = "A patch window was due at $when, but the tool was not running then.`n`nServers, in order:`n$list`n`nYes starts rebooting the servers that need it IMMEDIATELY, one by one.`n`nNo discards the plan (the default)."
        $icon    = [System.Windows.MessageBoxImage]::Warning
        $default = [System.Windows.MessageBoxResult]::No
    }
    $answer = [System.Windows.MessageBox]::Show($text, "Patch Window",
        [System.Windows.MessageBoxButton]::YesNo, $icon, $default)
    if ($answer -eq "Yes") {
        # An overdue plan is not scanned first: Yes there means "reboot now",
        # and the reboot starts on the next tick whatever the phase says.
        if ($overdue) {
            $saved.Mode  = 'None'
            $saved.Phase = 'Waiting'
            # The late start has just been agreed to; do not ask again.
            $saved.LastSeen = Get-Date
        }
        Start-PatchWindow -Plan $saved -Restored
    } else {
        Remove-Item -LiteralPath $script:PatchWindowFile -Force -ErrorAction SilentlyContinue
        Write-Log "Saved patch window for $when discarded"
    }
}

$script:PatchWindowXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Patch Window" Width="560" Height="620" MinWidth="460" MinHeight="480"
        WindowStartupLocation="CenterOwner" ResizeMode="CanResizeWithGrip"
        Background="#1e1e2e" Foreground="#cdd6f4" FontSize="13">
    <Window.Resources>__RESOURCES__</Window.Resources>
    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Describes the reboot only: what runs beforehand is the operator's
             choice further down, and this line used to contradict it. -->
        <TextBlock Grid.Row="0" TextWrapping="Wrap" Foreground="#a6adc8" Margin="0,0,0,10"
                   Text="At the time below, the servers are rebooted one by one, in the order set here. Only those that need a reboot by then are, and each is scanned after it comes back, before the next one goes down."/>

        <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,6">
            <TextBlock Text="Servers:" Foreground="#a6adc8" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <RadioButton x:Name="rbPwAll" Content="All" IsChecked="True" Foreground="#cdd6f4"
                         VerticalContentAlignment="Center" Margin="0,0,12,0"/>
            <RadioButton x:Name="rbPwSelected" Content="Selected" Foreground="#cdd6f4"
                         VerticalContentAlignment="Center"/>
        </StackPanel>

        <Grid Grid.Row="2" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <ListBox x:Name="lbPwServers" Grid.Column="0" Background="#181825" Foreground="#cdd6f4"
                     BorderBrush="#45475a">
                <!-- The stock item template greys out a selected row once the
                     list loses focus - which it does the moment Up or Down is
                     pressed - leaving the row being moved unreadable. -->
                <ListBox.ItemContainerStyle>
                    <Style TargetType="ListBoxItem">
                        <Setter Property="Foreground" Value="#cdd6f4"/>
                        <Setter Property="Padding" Value="4,2"/>
                        <Setter Property="Template">
                            <Setter.Value>
                                <ControlTemplate TargetType="ListBoxItem">
                                    <Border x:Name="row" Background="Transparent" CornerRadius="3"
                                            Padding="{TemplateBinding Padding}">
                                        <ContentPresenter/>
                                    </Border>
                                    <ControlTemplate.Triggers>
                                        <Trigger Property="IsMouseOver" Value="True">
                                            <Setter TargetName="row" Property="Background" Value="#313244"/>
                                        </Trigger>
                                        <Trigger Property="IsSelected" Value="True">
                                            <Setter TargetName="row" Property="Background" Value="#45475a"/>
                                        </Trigger>
                                    </ControlTemplate.Triggers>
                                </ControlTemplate>
                            </Setter.Value>
                        </Setter>
                    </Style>
                </ListBox.ItemContainerStyle>
                <ListBox.ItemTemplate>
                    <DataTemplate>
                        <StackPanel Orientation="Horizontal">
                            <CheckBox IsChecked="{Binding Include, Mode=TwoWay}" VerticalAlignment="Center"
                                      Margin="0,0,6,0" ToolTip="Untick to leave this server out of the window"/>
                            <TextBlock x:Name="pos" Text="{Binding Position}" Width="30" Foreground="#6c7086"/>
                            <TextBlock Text="{Binding ServerName}" Width="170"/>
                            <TextBlock x:Name="hint" Text="{Binding Hint}" Foreground="#6c7086"/>
                        </StackPanel>
                        <!-- The dim grey is lost on the selection colour. -->
                        <DataTemplate.Triggers>
                            <DataTrigger Binding="{Binding IsSelected, RelativeSource={RelativeSource AncestorType=ListBoxItem}}" Value="True">
                                <Setter TargetName="pos" Property="Foreground" Value="#bac2de"/>
                                <Setter TargetName="hint" Property="Foreground" Value="#bac2de"/>
                            </DataTrigger>
                        </DataTemplate.Triggers>
                    </DataTemplate>
                </ListBox.ItemTemplate>
            </ListBox>
            <StackPanel Grid.Column="1" Margin="8,0,0,0">
                <Button x:Name="btnPwUp" Content="Up" ToolTip="Reboot the highlighted server earlier"/>
                <Button x:Name="btnPwDown" Content="Down" ToolTip="Reboot the highlighted server later"/>
            </StackPanel>
        </Grid>

        <StackPanel Grid.Row="3" Margin="0,0,0,10">
            <TextBlock Text="Before the reboot:" Foreground="#a6adc8" Margin="0,0,0,4"/>
            <RadioButton x:Name="rbPwScanInstall" Content="Scan and install now (parallel)" IsChecked="True"
                         Foreground="#cdd6f4" Margin="0,2" VerticalContentAlignment="Center"
                         ToolTip="The usual routine: find the missing updates and install them now"/>
            <RadioButton x:Name="rbPwScanOnly" Content="Scan only - the updates are already installed"
                         Foreground="#cdd6f4" Margin="0,2" VerticalContentAlignment="Center"
                         ToolTip="For servers patched outside this tool. The scan is what finds out which of them Windows is waiting to restart."/>
            <RadioButton x:Name="rbPwNothing" Content="Nothing - use what the grid already says"
                         Foreground="#cdd6f4" Margin="0,2" VerticalContentAlignment="Center"
                         ToolTip="Reboot decided from the last scan in the grid, however old it is"/>
        </StackPanel>

        <StackPanel Grid.Row="4" Orientation="Horizontal" Margin="0,0,0,6">
            <TextBlock Text="Reboot on:" Foreground="#a6adc8" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <ComboBox x:Name="cboPwDay" Width="220" VerticalAlignment="Center"/>
            <TextBlock Text="at" Foreground="#a6adc8" VerticalAlignment="Center" Margin="10,0,8,0"/>
            <TextBox x:Name="txtPwTime" Width="70" Text="02:00" VerticalContentAlignment="Center"
                     ToolTip="24-hour time on this computer's clock, e.g. 02:00"/>
        </StackPanel>

        <TextBlock Grid.Row="5" x:Name="txtPwError" Foreground="#f38ba8" TextWrapping="Wrap" Margin="0,0,0,6"/>

        <StackPanel Grid.Row="6" Orientation="Horizontal" HorizontalAlignment="Right">
            <Button x:Name="btnPwOk" Content="Schedule..." Style="{StaticResource AccentButton}" IsDefault="True"/>
            <Button x:Name="btnPwCancel" Content="Cancel" IsCancel="True"/>
        </StackPanel>
    </Grid>
</Window>
'@

# Collects a plan. Returns it, or $null if the operator backed out.
function Show-PatchWindowDialog {
    # The dialog wears the main window's styles. They are copied in as text:
    # a StaticResource has to resolve while the XAML is being parsed.
    $resources = $xaml.DocumentElement.ChildNodes |
        Where-Object { $_.LocalName -eq 'Window.Resources' } | Select-Object -First 1
    [xml]$dx = $script:PatchWindowXaml.Replace('__RESOURCES__', $resources.InnerXml)
    $dlg = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($dx))
    $dlg.Owner = $window

    $c = @{}
    foreach ($n in 'rbPwAll', 'rbPwSelected', 'lbPwServers', 'btnPwUp', 'btnPwDown',
                   'rbPwScanInstall', 'rbPwScanOnly', 'rbPwNothing',
                   'cboPwDay', 'txtPwTime', 'txtPwError', 'btnPwOk', 'btnPwCancel') {
        $c[$n] = $dlg.FindName($n)
    }

    # Snapshots taken here, outside the handlers: those are closures and do not
    # see $script: state.
    $all      = @($script:ServerData)
    $selected = @($script:ServerData | Where-Object { $_.Selected })
    $items    = [System.Collections.ObjectModel.ObservableCollection[PSObject]]::new()
    $state    = @{ Plan = $null }
    $c.lbPwServers.ItemsSource = $items

    $renumber = {
        param([int]$Keep = -1)
        for ($i = 0; $i -lt $items.Count; $i++) { $items[$i].Position = "$($i + 1)." }
        $c.lbPwServers.Items.Refresh()
        if ($Keep -ge 0) { $c.lbPwServers.SelectedIndex = $Keep }
    }.GetNewClosure()

    $fill = {
        $items.Clear()
        $src = if ($c.rbPwSelected.IsChecked) { $selected } else { $all }
        foreach ($s in $src) {
            $items.Add([PSCustomObject]@{
                Include    = $true
                Position   = ""
                ServerName = $s.ServerName
                Hint       = "$($s.Status), reboot: $($s.RebootRequired)"
            })
        }
        & $renumber
    }.GetNewClosure()

    $today = (Get-Date).Date
    for ($d = 0; $d -le 7; $d++) {
        $day  = $today.AddDays($d)
        $note = if ($d -eq 0) { " (today)" } elseif ($d -eq 1) { " (tomorrow)" } else { "" }
        $item = New-Object System.Windows.Controls.ComboBoxItem
        $item.Content = $day.ToString('ddd dd.MM.yyyy') + $note
        $item.Tag     = $day
        $c.cboPwDay.Items.Add($item) | Out-Null
    }
    $c.cboPwDay.SelectedIndex = 1

    if ($selected.Count -gt 0 -and $selected.Count -lt $all.Count) { $c.rbPwSelected.IsChecked = $true }
    & $fill
    $c.rbPwAll.Add_Checked($fill)
    $c.rbPwSelected.Add_Checked($fill)

    $c.btnPwUp.Add_Click({
        $i = $c.lbPwServers.SelectedIndex
        if ($i -gt 0) { $items.Move($i, $i - 1); & $renumber ($i - 1) }
    }.GetNewClosure())
    $c.btnPwDown.Add_Click({
        $i = $c.lbPwServers.SelectedIndex
        if ($i -ge 0 -and $i -lt $items.Count - 1) { $items.Move($i, $i + 1); & $renumber ($i + 1) }
    }.GetNewClosure())

    $c.btnPwOk.Add_Click({
        $names = @($items | Where-Object { $_.Include } | ForEach-Object { $_.ServerName })
        $mode = if ($c.rbPwScanOnly.IsChecked) { 'ScanOnly' }
                elseif ($c.rbPwNothing.IsChecked) { 'None' }
                else { 'ScanInstall' }
        $r = New-PatchWindowPlan -Day $c.cboPwDay.SelectedItem.Tag -TimeText $c.txtPwTime.Text `
                                 -Servers $names -Mode $mode
        if (-not $r.Ok) { $c.txtPwError.Text = $r.Error; return }
        $state.Plan = $r.Plan
        $dlg.DialogResult = $true
    }.GetNewClosure())

    if ($dlg.ShowDialog()) { return $state.Plan }
    return $null
}

$ui.btnPatchWindow.Add_Click({
    if (-not (Ensure-Credential)) { return }
    if ($script:PatchWindow) {
        [System.Windows.MessageBox]::Show(
            "A patch window is already scheduled for $($script:PatchWindow.RebootAt.ToString('dd.MM.yyyy HH:mm')).`n`nCancel it first - the Cancel button is next to the countdown at the bottom.",
            "Patch Window", "OK", "Information") | Out-Null
        return
    }
    if ($script:SequentialRunning -or $script:RebootQueueRunning) {
        [System.Windows.MessageBox]::Show(
            "A sequential run is still in progress. Wait for it to finish before planning a patch window.",
            "Busy", "OK", "Information") | Out-Null
        return
    }
    if ($script:ServerData.Count -eq 0) { return }

    $plan = Show-PatchWindowDialog
    if (-not $plan) { return }

    $confirm = [System.Windows.MessageBox]::Show(
        (Get-PatchWindowSummary -Plan $plan), "Confirm Patch Window",
        [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
    if ($confirm -ne "Yes") { return }

    Start-PatchWindow -Plan $plan
})

$script:SmtpXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Email Notifications" Width="540" SizeToContent="Height"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#1e1e2e" Foreground="#cdd6f4" FontSize="13">
    <Window.Resources>__RESOURCES__</Window.Resources>
    <StackPanel Margin="16">
        <CheckBox x:Name="chkMailEnabled" Content="Send the result of a run by email" Margin="0,0,0,10"
                  ToolTip="Nothing is sent while this is off, whatever else is set here"/>

        <Grid Margin="0,0,0,8">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="110"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="70"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>

            <TextBlock Grid.Row="0" Grid.Column="0" Text="SMTP server:" Foreground="#a6adc8" VerticalAlignment="Center"/>
            <TextBox   Grid.Row="0" Grid.Column="1" x:Name="txtMailServer" Margin="0,3" VerticalContentAlignment="Center"
                       ToolTip="Host name of the relay, e.g. smtp.example.local"/>
            <TextBlock Grid.Row="0" Grid.Column="2" Text="Port:" Foreground="#a6adc8" VerticalAlignment="Center" Margin="10,0,6,0"/>
            <TextBox   Grid.Row="0" Grid.Column="3" x:Name="txtMailPort" Margin="0,3" VerticalContentAlignment="Center"/>

            <TextBlock Grid.Row="1" Grid.Column="0" Text="From:" Foreground="#a6adc8" VerticalAlignment="Center"/>
            <TextBox   Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="3" x:Name="txtMailFrom" Margin="0,3"
                       VerticalContentAlignment="Center" ToolTip="The address the mail is sent as"/>

            <TextBlock Grid.Row="2" Grid.Column="0" Text="To:" Foreground="#a6adc8" VerticalAlignment="Center"/>
            <TextBox   Grid.Row="2" Grid.Column="1" Grid.ColumnSpan="3" x:Name="txtMailTo" Margin="0,3"
                       VerticalContentAlignment="Center" ToolTip="One or more addresses, separated by commas"/>
        </Grid>

        <CheckBox x:Name="chkMailSsl" Content="Use TLS (usually port 587)" Margin="0,0,0,10"/>

        <TextBlock Text="Relay authentication:" Foreground="#a6adc8" Margin="0,0,0,4"/>
        <RadioButton x:Name="rbMailAnon" Content="Anonymous" IsChecked="True" Foreground="#cdd6f4" Margin="0,2"
                     VerticalContentAlignment="Center" ToolTip="Internal relays usually accept mail from a known host without a password"/>
        <RadioButton x:Name="rbMailAuth" Content="User name and password" Foreground="#cdd6f4" Margin="0,2"
                     VerticalContentAlignment="Center"/>
        <Grid Margin="20,4,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="100"/>
                <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Text="User:" Foreground="#a6adc8" VerticalAlignment="Center"/>
            <TextBox   Grid.Row="0" Grid.Column="1" x:Name="txtMailUser" Margin="0,3" VerticalContentAlignment="Center"/>
            <TextBlock Grid.Row="1" Grid.Column="0" Text="Password:" Foreground="#a6adc8" VerticalAlignment="Center"/>
            <PasswordBox Grid.Row="1" Grid.Column="1" x:Name="pwdMail" Margin="0,3" Padding="6,4"
                         Background="#313244" Foreground="#cdd6f4" BorderBrush="#585b70"
                         ToolTip="Stored encrypted for this Windows account on this computer only"/>
        </Grid>

        <TextBlock Text="Send an email when:" Foreground="#a6adc8" Margin="0,0,0,4"/>
        <CheckBox x:Name="chkMailPatchWindow" Content="A patch window finishes" Margin="0,2"
                  ToolTip="The morning report: rebooted, clean, need attention, skipped"/>
        <CheckBox x:Name="chkMailHalt" Content="A run is halted because logons are being rejected" Margin="0,2"
                  ToolTip="Without this, a halted night window is only a silence"/>
        <CheckBox x:Name="chkMailInstall" Content="An install started by hand finishes" Margin="0,2"/>
        <CheckBox x:Name="chkMailReboot" Content="A reboot started by hand finishes" Margin="0,2"/>

        <TextBlock x:Name="txtMailError" Foreground="#f38ba8" TextWrapping="Wrap" Margin="0,10,0,0"/>

        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
            <Button x:Name="btnMailTest" Content="Send test" ToolTip="Sends one message with these settings, right now"/>
            <Button x:Name="btnMailOk" Content="Save" Style="{StaticResource AccentButton}" IsDefault="True"/>
            <Button x:Name="btnMailCancel" Content="Cancel" IsCancel="True"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

# Builds a config object out of what the dialog currently shows. Separate from
# the dialog so the same parsing is used by Save and by Send test.
function Read-SmtpDialog {
    param($Controls, $Current)
    $c = New-SmtpConfig
    $c.Enabled  = [bool]$Controls.chkMailEnabled.IsChecked
    $c.Server   = $Controls.txtMailServer.Text.Trim()
    $c.Port     = $Controls.txtMailPort.Text.Trim()
    $c.UseSsl   = [bool]$Controls.chkMailSsl.IsChecked
    $c.From     = $Controls.txtMailFrom.Text.Trim()
    $c.To       = ConvertTo-Recipients -Text $Controls.txtMailTo.Text
    if ($Controls.rbMailAuth.IsChecked) {
        $c.AuthUser = $Controls.txtMailUser.Text.Trim()
        # An empty password box means "keep the stored one": the dialog never
        # shows a password back, so typing nothing must not erase it.
        if ($Controls.pwdMail.SecurePassword.Length -gt 0) {
            $c.Password = $Controls.pwdMail.SecurePassword.Copy()
            $c.Password.MakeReadOnly()
        } elseif ($Current -and "$($Current.AuthUser)" -eq $c.AuthUser) {
            $c.Password = $Current.Password
        }
    }
    foreach ($e in $script:NotifyEvents) {
        $c.Events[$e] = [bool]$Controls["chkMail$e"].IsChecked
    }
    return $c
}

function Show-SmtpDialog {
    $resources = $xaml.DocumentElement.ChildNodes |
        Where-Object { $_.LocalName -eq 'Window.Resources' } | Select-Object -First 1
    [xml]$dx = $script:SmtpXaml.Replace('__RESOURCES__', $resources.InnerXml)
    $dlg = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($dx))
    $dlg.Owner = $window

    $c = @{}
    foreach ($n in 'chkMailEnabled', 'txtMailServer', 'txtMailPort', 'txtMailFrom', 'txtMailTo',
                   'chkMailSsl', 'rbMailAnon', 'rbMailAuth', 'txtMailUser', 'pwdMail',
                   'chkMailPatchWindow', 'chkMailHalt', 'chkMailInstall', 'chkMailReboot',
                   'txtMailError', 'btnMailTest', 'btnMailOk', 'btnMailCancel') {
        $c[$n] = $dlg.FindName($n)
    }

    $current = $script:Smtp
    $c.chkMailEnabled.IsChecked = [bool]$current.Enabled
    $c.txtMailServer.Text       = "$($current.Server)"
    $c.txtMailPort.Text         = "$($current.Port)"
    $c.txtMailFrom.Text         = "$($current.From)"
    $c.txtMailTo.Text           = (@($current.To) -join ', ')
    $c.chkMailSsl.IsChecked     = [bool]$current.UseSsl
    $c.txtMailUser.Text         = "$($current.AuthUser)"
    if ("$($current.AuthUser)".Trim()) { $c.rbMailAuth.IsChecked = $true }
    foreach ($e in $script:NotifyEvents) { $c["chkMail$e"].IsChecked = [bool]$current.Events[$e] }

    # The handlers below are closures: an assignment to a $script: variable in
    # one of them sets a copy nobody reads, and a function called from one sees
    # the same emptiness. So the dialog only fills this hashtable - mutating an
    # object does work - and the saving happens out here, in the function.
    $state = @{ Saved = $false; Config = $null }

    $c.btnMailTest.Add_Click({
        $cfg = Read-SmtpDialog -Controls $c -Current $current
        $verdict = Test-SmtpConfig -Config $cfg
        if (-not $verdict.Ok) {
            $c.txtMailError.Text = "Cannot send a test: $($verdict.Problems -join '; ')."
            return
        }
        $c.txtMailError.Text = "Sending..."
        Send-TestNotification -Config $cfg
    }.GetNewClosure())

    $c.btnMailOk.Add_Click({
        $cfg = Read-SmtpDialog -Controls $c -Current $current
        # Half-filled settings are only refused when they would be used.
        if ($cfg.Enabled) {
            $verdict = Test-SmtpConfig -Config $cfg
            if (-not $verdict.Ok) {
                $c.txtMailError.Text = "$($verdict.Problems -join '; ')."
                return
            }
        }
        $state.Config = $cfg
        $state.Saved  = $true
        $dlg.DialogResult = $true
    }.GetNewClosure())

    $dlg.ShowDialog() | Out-Null
    if (-not $state.Saved) { return $false }
    $script:Smtp = $state.Config
    Save-SmtpConfig
    return $true
}

# The test send is deliberately the real thing: same job, same script block, so
# a relay that refuses the real mail refuses this too.
function Send-TestNotification {
    param($Config)
    $msg = New-NotificationMessage -Event 'Test' `
        -Summary "Test message from Server Patch Tool" `
        -Lines @("If this arrived, the settings work. Nothing was patched or rebooted to send it.")
    Write-Log "Sending a test email to $(@($Config.To) -join ', ')..."
    Start-AsyncJob -ScriptBlock $script:SmtpSendScript `
                   -Arguments @($Config.Server, [int]$Config.Port, [bool]$Config.UseSsl, $Config.From,
                                [string[]]@($Config.To), (Get-SmtpCredential -Config $Config),
                                $msg.Subject, $msg.Body) `
                   -OnComplete {
        param($result)
        $r = $result | Select-Object -First 1
        Complete-Notification -Result $r -What "test" | Out-Null
        if ($r -and $r.Success) {
            Show-Notice -Title "Email Notifications" `
                -Text "The test message was accepted by the relay. Check the inbox."
        } else {
            $why = if ($r -and $r.Error) { $r.Error } else { "the send job returned nothing" }
            Show-Notice -Title "Email Notifications" -Icon "Warning" `
                -Text "The test message was not sent:`n`n$why"
        }
    }.GetNewClosure()
}

$ui.btnEmail.Add_Click({
    if (Show-SmtpDialog) {
        $c = $script:Smtp
        if ($c.Enabled) {
            $events = @($script:NotifyEvents | Where-Object { $c.Events[$_] })
            Write-Log "Email notifications on: $($c.Server):$($c.Port) -> $(@($c.To) -join ', '); events: $(@($events) -join ', ')"
        } else {
            Write-Log "Email notifications off"
        }
    }
})

$ui.btnCancelPatchWindow.Add_Click({
    if (-not $script:PatchWindow) { return }
    $confirm = [System.Windows.MessageBox]::Show(
        "Cancel the patch window for $($script:PatchWindow.RebootAt.ToString('dd.MM.yyyy HH:mm'))?`n`nNo server will be rebooted by it. Scans or installs it has already started carry on.",
        "Cancel Patch Window",
        [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question,
        # No is the default, as in every patch-window prompt: a reflexive Enter
        # must not throw away the night's plan.
        [System.Windows.MessageBoxResult]::No)
    if ($confirm -eq "Yes") { Clear-PatchWindow }
})

# Export CSV
$ui.btnExportCSV.Add_Click({
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter = "CSV files (*.csv)|*.csv"
    $dlg.FileName = "PatchStatus_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
    if ($dlg.ShowDialog()) {
        $script:ServerData | Select-Object ServerName, Status, Available, Installed, RebootRequired, LastScan, Details |
            Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
        Write-Log "Exported results to $($dlg.FileName)"
    }
})

# Credentials drop-down: a left click opens the button's menu under it
$ui.btnCredentialsMenu.Add_Click({
    $menu = $ui.btnCredentialsMenu.ContextMenu
    $menu.PlacementTarget = $ui.btnCredentialsMenu
    $menu.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
    $menu.IsOpen = $true
})

# Add credential
$ui.btnAddCredential.Add_Click({
    Add-CredentialSet -Message "Enter credentials (domain\username)`nMultiple credential sets can be added for different domains."
})

# Manage credentials (view/remove)
$ui.btnManageCredentials.Add_Click({
    if ($script:Credentials.Count -eq 0) {
        [System.Windows.MessageBox]::Show("No credentials added yet.", "Manage Credentials", "OK", "Information")
        return
    }
    # Inside the Where-Object, $_ is the server entry rather than the credential
    # label, so the old one-liner compared an entry against itself and always
    # reported 0 servers. Bind the label to a named variable instead.
    $list = foreach ($label in @($script:Credentials.Keys)) {
        $isDefault   = if ($label -eq $script:DefaultCredentialLabel) { " (default)" } else { "" }
        $serverCount = @($script:ServerData | Where-Object { $_.CredentialLabel -eq $label }).Count
        "$label$isDefault - $serverCount server(s)"
    }
    $msg = "Current credentials:`n`n$($list -join "`n")`n`nTo remove a credential, enter the username below (leave empty to cancel):"
    try {
        $toRemove = [Microsoft.VisualBasic.Interaction]::InputBox($msg, "Manage Credentials", "")
    } catch {
        $toRemove = ""
    }
    Remove-CredentialSet -Label $toRemove | Out-Null
})

# Change the password on an existing credential
$ui.btnChangePassword.Add_Click({
    $label = Select-CredentialLabel -Title "Change Password" -Prompt "Change the password of which credential?"
    if (-not $label) { return }

    # The username box comes pre-filled but stays editable. Only the password is
    # taken from it: the label is what every server entry stores, so renaming an
    # account here would strand all of them. That is Add Credential plus Manage.
    $cred = Get-Credential -UserName $label -Message "Enter the new password for $label"
    if (-not $cred) { return }
    if ($cred.UserName -ne $label) {
        Write-Log "Username edited in the password prompt - only the password of $label was changed" "WARN"
    }
    if (-not (Set-CredentialPassword -Label $label -Password $cred.Password)) {
        [System.Windows.MessageBox]::Show("The password was not changed - it must not be empty.", "Change Password", "OK", "Warning")
    }
})

# Check that a credential still authenticates, before a maintenance window does
$ui.btnTestCredential.Add_Click({
    $label = Select-CredentialLabel -Title "Test Credential" -Prompt "Test which credential?"
    if (-not $label) { return }

    # Prefer whatever the operator is already looking at, then any server that
    # uses this account, and only ask when the grid cannot answer.
    $target = ""
    $selected = $ui.dgServers.SelectedItem
    if ($selected) {
        $target = $selected.ServerName
    } else {
        $bound = @($script:ServerData | Where-Object { $_.CredentialLabel -eq $label } | Select-Object -First 1)
        if ($bound.Count -gt 0) { $target = $bound[0].ServerName }
    }
    if (-not $target) {
        try {
            $target = [Microsoft.VisualBasic.Interaction]::InputBox(
                "Test '$label' against which server?", "Test Credential", "")
        } catch {
            $target = ""
        }
    }
    if (-not $target) { return }

    Invoke-CredentialTest -Label $label -ServerName $target.Trim() | Out-Null
})

# Updates to hold back on every install
$ui.btnHeldBackKB.Add_Click({
    $current = ($script:ExcludedKB | ForEach-Object { "KB$_" }) -join ', '
    $msg = "Updates to skip on every install, by KB number.`n`n" +
           "Separate them however you like - KB5120238, 5034441 - and clear the box to hold back nothing (you will be asked to confirm).`n`n" +
           "Anything that is not a KB number is dropped."
    try {
        $answer = [Microsoft.VisualBasic.Interaction]::InputBox($msg, "Held-back KBs", $current)
    } catch {
        return
    }
    if (-not (Update-ExcludedKB -Text $answer)) { return }

    $kept = @($script:ExcludedKB | Where-Object { $_ })
    $shown = if ($kept.Count -gt 0) {
        ($kept | ForEach-Object { "KB$_" }) -join ', '
    } else { "nothing" }
    [System.Windows.MessageBox]::Show(
        "Now holding back: $shown", "Held-back KBs", "OK", "Information") | Out-Null
})

# Context menu handlers
$ui.ctxScan.Add_Click({
    $selected = $ui.dgServers.SelectedItem
    if ($selected) { Invoke-ScanServer -ServerName $selected.ServerName }
})

$ui.ctxInstall.Add_Click({
    $selected = $ui.dgServers.SelectedItem
    if ($selected) { Invoke-InstallServer -ServerName $selected.ServerName }
})

$ui.ctxReboot.Add_Click({
    $selected = $ui.dgServers.SelectedItem
    if ($selected) { Invoke-RebootServer -ServerName $selected.ServerName }
})

$ui.ctxViewUpdates.Add_Click({
    $selected = $ui.dgServers.SelectedItem
    if ($selected -and $selected.UpdateList -and $selected.UpdateList.Count -gt 0) {
        $list = ($selected.UpdateList | ForEach-Object {
            "KB$($_.KB)  [$($_.Severity)]  $($_.Title)  ($($_.Size) MB)"
        }) -join "`n"
        [System.Windows.MessageBox]::Show(
            "Available updates for $($selected.ServerName):`n`n$list",
            "Available Updates - $($selected.ServerName)",
            "OK", "Information"
        )
    } else {
        [System.Windows.MessageBox]::Show(
            "No update details available. Scan the server first.",
            "No Data", "OK", "Information"
        )
    }
})

$ui.ctxAssignCredential.Add_Click({
    $selected = @($ui.dgServers.SelectedItems)
    if ($selected.Count -eq 0) { return }

    if ($script:Credentials.Count -eq 0) {
        [System.Windows.MessageBox]::Show(
            "No credentials available. Add a credential first via Credentials > Add Credential.",
            "No Credentials", "OK", "Information"
        )
        return
    }

    $credList = @($script:Credentials.Keys)
    $options = for ($i = 0; $i -lt $credList.Count; $i++) { "$($i+1). $($credList[$i])" }
    $msg = "Assign credential to $($selected.Count) server(s):`n`n$($options -join "`n")`n`nEnter the number:"
    try {
        $choice = [Microsoft.VisualBasic.Interaction]::InputBox($msg, "Assign Credential", "1")
    } catch {
        $choice = ""
    }
    if ($choice) {
        $idx = 0
        if ([int]::TryParse($choice, [ref]$idx) -and $idx -ge 1 -and $idx -le $credList.Count) {
            $newLabel = $credList[$idx - 1]
            foreach ($s in $selected) {
                $entry = $script:ServerData | Where-Object { $_.ServerName -eq $s.ServerName } | Select-Object -First 1
                if ($entry) { $entry.CredentialLabel = $newLabel }
            }
            $ui.dgServers.Items.Refresh()
            Save-ServerList
            Write-Log "Assigned credential '$newLabel' to $($selected.Count) server(s)"
        }
    }
})

$ui.ctxSelectAll.Add_Click({
    foreach ($s in $script:ServerData) { $s.Selected = $true }
    $ui.dgServers.Items.Refresh()
})

$ui.ctxDeselectAll.Add_Click({
    foreach ($s in $script:ServerData) { $s.Selected = $false }
    $ui.dgServers.Items.Refresh()
})

$ui.ctxRemove.Add_Click({
    $selected = $ui.dgServers.SelectedItem
    if ($selected) {
        $script:ServerData.Remove($selected) | Out-Null
        Update-ServerCount
        Save-ServerList
    }
})

# Stop everything
$ui.btnStop.Add_Click({
    if ($script:ActiveJobs.Count -eq 0 -and
        $script:SequentialQueue.Count -eq 0 -and
        $script:RebootQueue.Count -eq 0) { return }

    $confirm = [System.Windows.MessageBox]::Show(
        "Stop all operations?`n`nServers still queued will not be started, and monitoring will stop.`n`nWork already sent to a server cannot be recalled: an install that has begun will finish on its own, and a reboot that has been issued will still happen.",
        "Confirm Stop",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning
    )
    if ($confirm -eq "Yes") { Stop-AllOperations }
})

# Remember credentials on/off. Unchecking deletes the stored file straight
# away rather than at exit, so the secret is gone the moment the user says so.
$ui.chkRememberCredentials.Add_Checked({
    Save-Credentials
    Write-Log "Credentials will be remembered for the next launch (encrypted for this Windows account)"
})

$ui.chkRememberCredentials.Add_Unchecked({
    Remove-SavedCredentials
    Write-Log "Saved credentials deleted from disk"
})

# Clear log
$ui.btnClearLog.Add_Click({
    $ui.txtLog.Clear()
})

# -- Cleanup on close ---------------------------------------------------------
# Closing is the one thing that silently kills a scheduled patch window, so it
# is asked about. The plan stays on disk and is offered again at the next start.
$window.Add_Closing({
    param($src, $e)
    if (-not $script:PatchWindow) { return }
    if ($script:PatchWindow.Phase -eq 'Rebooting') {
        # The reboots have begun: closing now leaves the queue half done, which
        # is worse than never starting it.
        $queued = $script:RebootQueue.Count
        $text = "The patch window reboot is in progress: $queued more server(s) are queued after the current one.`n`nClosing the tool now stops the queue - they will not be rebooted - and stops watching the server being rebooted, so its check and the final report are lost. A reboot already sent still happens.`n`nThe servers not yet rebooted will be offered again the next time the tool starts.`n`nClose anyway?"
        $title = "Patch Window In Progress"
    } else {
        $text = "A patch window is scheduled for $($script:PatchWindow.RebootAt.ToString('dd.MM.yyyy HH:mm')).`n`nClosing the tool means nothing will happen at that time. It will be offered again the next time the tool starts.`n`nClose anyway?"
        $title = "Patch Window Scheduled"
    }
    # No is the default: a reflexive Enter must not cancel the night's work.
    $answer = [System.Windows.MessageBox]::Show($text, $title,
        [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning,
        [System.Windows.MessageBoxResult]::No)
    if ($answer -ne "Yes") { $e.Cancel = $true }
})

$window.Add_Closed({
    Save-ServerList
    $script:JobTimer.Stop()
    foreach ($job in $script:ActiveJobs) {
        try { $job.PowerShell.Stop(); $job.PowerShell.Dispose() } catch {}
    }
    if ($script:RunspacePool) { $script:RunspacePool.Dispose() }
})

# -- Load VisualBasic assembly for InputBox (AD browser) ----------------------
try { Add-Type -AssemblyName Microsoft.VisualBasic } catch {}

# -- Launch --------------------------------------------------------------------
# Bring back today's log first, before this session appends anything to it.
Restore-LogWindow

Write-Log "Server Patch Tool started"

# Load saved servers
Load-ServerList

# And whatever the operator has decided not to install
Load-ExcludedKB | Out-Null

# Where the results of a run should be sent, if anywhere
Load-SmtpConfig | Out-Null

# Restore saved credentials. Setting the checkbox fires Add_Checked, which
# re-saves the same data - harmless, and it keeps the box honest about state.
if (Load-Credentials) {
    $ui.chkRememberCredentials.IsChecked = $true
} else {
    Write-Log "Please authenticate to begin managing servers"
}

# Prompt for credentials on startup, but only if nothing was restored.
$window.Add_ContentRendered({
    if ($script:Credentials.Count -eq 0) {
        $result = Add-CredentialSet -Message "Enter primary credentials for server management (domain\username)`nYou can add more credentials later for other domains."
        if (-not $result) {
            Write-Log "No credentials provided. Add credentials via Credentials > Add Credential." "WARN"
        }
    }
    # After the credentials, which a restored plan will need.
    Resume-PatchWindow
})

$window.ShowDialog() | Out-Null
