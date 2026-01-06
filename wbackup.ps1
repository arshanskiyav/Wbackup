######
###
#
# The script create backup using wbadmin
# The script support backup rotation and reporting
#
###
######

$pcName = $env:computername # PC Name
$backupDir = "\\10.10.0.4\BACKUP\SRV\$pcName" # Backup root folder
$backupName = "full-backup-{0}" -f (Get-Date).ToString('yyyy_MM_dd')
$backupFullPath = "$backupDir\$backupName-0" # Backup full path
$IndexBackupOfToday = 0 # It is necessary to create a name for the backup folder if a folder with a similar name already exist
$ErrorCount = 0
$ArchCount = 5 # Number of backup copies

# Create backup folder
# Increase index if folder already exist
while (Test-Path "$backupFullPath") {
    $backupFullPath = "$backupDir\$backupName-$IndexBackupOfToday"
    $IndexBackupOfToday++
}

$LogFile = "$backupFullPath\script.log" # Script log
$LogFileLocal = "C:\usr\backup_log\$backupName-$IndexBackupOfToday.log" # Local log for trport
$LogFileBackTemp = "C:\usr\backup_log\backup.log" # Local log for trport
$LogFileBack = "$backupFullPath\backup.log" # Backup log

function Logging($Message, [string]$LogFile,[string]$LogFileLocal, $Level = 0) {
    #IsNullOrWhiteSpace - this determine the value is empty or not.
    if ([string]::IsNullOrWhiteSpace($Message)) { return }

    $mLevel = @{
        0 = @{label = "[INF]"; color = "White"}
        1 = @{label = "[WAR]"; color = "Yellow"}
        2 = @{label = "[ERR]"; color = "Red"}
    }[$Level]

    $CurrentTimeStamp = Get-Date -Format "dd.MM.yyyy`tHH:mm:ss"
    Write-Host "$Message" -ForegroundColor $mLevel.color

    if (-not ([string]::IsNullOrWhiteSpace($LogFile))) {
		if (-not (Test-Path $LogFile)) { New-Item -Path $LogFile -ItemType File -ErrorAction SilentlyContinue }
		
		if (Test-Path $LogFile) {
			"<br />$CurrentTimeStamp`t$($mLevel.label)`t$Message" | Out-File -FilePath $LogFile -Append -Encoding UTF8
		}
	}
	
	if (-not ([string]::IsNullOrWhiteSpace($LogFileLocal))) {
		if (-not (Test-Path $LogFileLocal)) { New-Item -Path $LogFileLocal -ItemType File -ErrorAction SilentlyContinue }
		
		if (Test-Path $LogFileLocal) {
			"<br />$CurrentTimeStamp`t$($mLevel.label)`t$Message" | Out-File -FilePath $LogFileLocal -Append -Encoding UTF8
		}
	}

}

New-Item -ItemType Directory -Path "$backupFullPath"
if (!$?){
	Logging $Error[0] "$LogFile" "$LogFileLocal" 2
	$ErrorCount++
	Logging "<b>Create backup directory FAILED!</b><br /><b>Backup not started!</b>" "$LogFile" "$LogFileLocal" 2
	
} else {
	Logging "Create directory completed" "$LogFile" "$LogFileLocal"
	
	Logging "Start system full backup" "$LogFile" "$LogFileLocal"
	wbadmin start backup -backupTarget:"$backupFullPath\" -allCritical -vssFull -quiet  2>&1 >> "$LogFileBack"
	if (!$?) {
		Logging $Error[0] "$LogFile" "$LogFileLocal" 2
		$ErrorCount++
		Logging "<b>Backup full ERROR!</b>" "$LogFile" "$LogFileLocal" 2
	}	else {
		Logging "Backup full completed" "$LogFile" "$LogFileLocal"
		$backupFullSize=("{0:N2} GB" -f ((Get-ChildItem "$backupFullPath\" -Recurse | Measure-Object -Property Length -Sum -ErrorAction Stop).Sum / 1GB))
		Logging "Backup folder size: $backupFullSize" "$LogFile" "$LogFileLocal"
	}
	
	Copy-Item -Path "$LogFileBack" -Destination $LogFileBackTemp
	
	# Deleting old backups if there were no backup errors
	if ( $ErrorCount -eq 0 ) {
		$GetOldArch = Get-ChildItem "$backupDir\*backup*" | Sort-Object -Property CreationTime | Select-Object -ExpandProperty Name
		While ( $GetOldArch.count -gt $ArchCount ) {
			$RemArch = $GetOldArch[0]
			Logging "Deleting old archives:" "$LogFile" "$LogFileLocal"
			Logging "Remove - $RemArch " "$LogFile" "$LogFileLocal"
			Remove-Item "$backupDir\$RemArch" -Force -Recurse
			if (!$?) {
				Logging  $Error[0] "$LogFile" "$LogFileLocal" 2
				Logging "<b>FAILED!</b>" "$LogFile" "$LogFileLocal" 2
			}
			$GetOldArch = Get-ChildItem "$backupDir\*backup*" | Sort-Object -Property CreationTime | Select-Object -ExpandProperty Name
		}
	} else {
		Logging "<b>Error count - $ErrorCount </b>" "$LogFile" "$LogFileLocal" 2
		if (Test-Path "$backupFullPath") {	
			Logging "Deleting broken archives:" "$LogFile" "$LogFileLocal" 1
			Logging "Remove - $backupFullPath " "$LogFile" "$LogFileLocal" 1
			Remove-Item "$backupFullPath" -Force -Recurse
			if (!$?) {
				Logging $Error[0] "$LogFile" "$LogFileLocal" 2
				Logging "<b>FAILED!</b>" "$LogFile" "$LogFileLocal" 2
			}
		}
	}
}

# Reporting
$mServer = "mail.COMPANY.COM"
$mMes = New-Object System.Net.Mail.MailMessage
$mMes.From = "backup@COMPANY.COM"
$mMes.To.Add("it@COMPANY.COM")
$mMes.IsBodyHtml = $true
$mMes.Body = Get-Content "$LogFileLocal"
if ( Test-Path "$LogFileBackTemp" ) {
	$mAtt = New-object Net.Mail.Attachment("$LogFileBackTemp")
	$mMes.Attachments.Add($mAtt)
}

# Change subject if there were backup errors
$mMes.Subject = "[COMPANY][BACKUP][$pcName] Report"
if ( $ErrorCount -ne 0 ) {
	$mMes.Subject = "[BAD][COMPANY][BACKUP][$pcName] Report"
}

$mCli = New-Object System.Net.Mail.SmtpClient($mServer)
$mCli.Send($mMes)
Remove-Item $LogFileBackTemp
