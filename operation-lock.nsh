; A kernel handle keeps the lock alive until the operation process exits.
!macro OperationLockName REPLACE
  StrCpy $0 "machine"
  !ifdef APP_USER_DIRECTORY
    ${If} $UserMode == "-user"
      StrCpy $0 "user:$LOCALAPPDATA"
    ${EndIf}
  !endif
  ${${REPLACE}} "${APP_KEY}:$0" "\" "|" "+" $0
  StrCpy $0 "Global\NSISKit:$0"
!macroend

!macro AcquireOperationLock REPLACE FAIL
  !insertmacro OperationLockName ${REPLACE}
  System::Call 'kernel32::CreateMutexW(p 0, i 0, w r0) p.r1 ?e'
  Pop $2
  ${If} $1 == 0
    StrCpy $Failure "Unable to reserve the ${APP_NAME} installation for this operation."
    Call ${FAIL}
  ${ElseIf} $2 == 183
    System::Call 'kernel32::CloseHandle(p r1)'
    StrCpy $Failure "Another ${APP_NAME} installation or removal is already in progress."
    Call ${FAIL}
  ${EndIf}
!macroend
