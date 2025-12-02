PRO ENVIWaterExtractionTask_UI
;------------------------------------------------------------------------------
; 功能: ENVI水体提取任务UI界面
; 描述: 为ENVIWaterExtractionTask提供图形用户界面，包括参数选择和结果显示
;
; 调用方式: 在ENVI中直接运行或通过ENVI工具箱调用
;
; 功能流程:
;   1. 加载水体提取任务文件
;   2. 显示参数选择对话框
;   3. 加载输入栅格并显示真彩色影像
;   4. 执行水体提取任务
;   5. 在ENVI视图中显示结果（栅格和矢量）
;------------------------------------------------------------------------------
  COMPILE_OPT IDL2

  ;----------------------------------------------------------------------------
  ; 1. 初始化ENVI会话和任务
  ;----------------------------------------------------------------------------
  ; 获取ENVI会话
  e = ENVI()

  ; 构建任务文件路径
  taskfile = FILE_DIRNAME(ROUTINE_FILEPATH()) + $
    '\ENVIWaterExtractionTask.task'

  ; 加载水体提取任务
  task = ENVITask(taskfile)

  ;----------------------------------------------------------------------------
  ; 2. 显示参数选择对话框
  ;----------------------------------------------------------------------------
  ui = e.UI
  r = ui.SelectTaskParameters(task)
  IF r NE 'OK' THEN RETURN  ; 用户取消操作，退出程序

  ;----------------------------------------------------------------------------
  ; 3. 加载并显示输入栅格（真彩色）
  ;----------------------------------------------------------------------------
  IF OBJ_VALID(task.INPUT_RASTER) THEN BEGIN
    ; 获取当前ENVI视图
    view = e.GetView()
    
    ; 创建输入栅格图层（432真彩色波段组合）
    ; 波段索引说明：[3,2,1] 对应 Sentinel-2 的 B04(红), B03(绿), B02(蓝)
    inputLayer = view.CreateLayer(task.INPUT_RASTER, $
      BANDS=[3,2,1], $                    ; 真彩色波段组合
      NAME='inputImage (432)', $          ; 图层名称
      ERROR=err)                          ; 错误信息
    
    ; 检查图层创建是否成功
    IF err NE '' THEN BEGIN
      PRINT, '输入栅格图层创建错误: ', err
    ENDIF
  ENDIF

  ;----------------------------------------------------------------------------
  ; 4. 执行水体提取任务
  ;----------------------------------------------------------------------------
  task.Execute

  ;----------------------------------------------------------------------------
  ; 5. 显示处理结果
  ;----------------------------------------------------------------------------
  ; 获取当前ENVI视图
  view = e.GetView()

  ; 添加水体提取栅格结果到视图
  IF OBJ_VALID(view) && OBJ_VALID(task.OUTPUT_RASTER) THEN BEGIN
    rasterLayer = view.CreateLayer(task.OUTPUT_RASTER, $
      ERROR=err)                          ; 错误信息
    
    ; 检查图层创建是否成功
    IF err NE '' THEN BEGIN
      PRINT, '栅格图层创建错误: ', err
    ENDIF
  ENDIF

  ; 添加矢量结果到数据集合（如果有）
  dataCol = e.DATA
  IF OBJ_VALID(task.OUTPUT_VECTOR) THEN BEGIN
    dataCol.Add, task.OUTPUT_VECTOR, $    ; 添加矢量到数据集合
      ERROR=err                            ; 错误信息
    
    ; 检查添加是否成功
    IF err NE '' THEN BEGIN
      PRINT, '矢量添加错误: ', err
    ENDIF
  ENDIF

  ; 添加矢量图层到视图（如果有）
  IF OBJ_VALID(view) && OBJ_VALID(task.OUTPUT_VECTOR) THEN BEGIN
    vectorLayer = view.CreateLayer(task.OUTPUT_VECTOR, $
      ERROR=err)                          ; 错误信息
    
    ; 检查图层创建是否成功
    IF err NE '' THEN BEGIN
      PRINT, '矢量图层创建错误: ', err
    ENDIF
  ENDIF

END