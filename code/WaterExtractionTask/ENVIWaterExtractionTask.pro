PRO ENVIWaterExtractionTask, $
  INPUT_RASTER=input_raster, $
  thresholdValue=thresholdValue, $
  smoothSize=smoothSize, $
  minArea=minArea, $
  OUTPUT_RASTER_URI=output_raster_uri, $
  OUTPUT_VECTOR_URI=output_vector_uri
;------------------------------------------------------------------------------
; 功能: ENVI水体提取任务
; 描述: 基于NDWI指数的水体提取，包括分类、平滑和聚合处理
;
; 参数:
;   INPUT_RASTER: 输入栅格对象，必须是有效的ENVI栅格
;   thresholdValue: NDWI阈值，默认0.0，大于该值的像素被识别为水体
;   smoothSize: 平滑核大小，默认5，必须是大于等于3的奇数
;   minArea: 最小水体面积（单位：公顷），默认0.05
;   OUTPUT_RASTER_URI: 输出栅格文件路径，必须指定
;   OUTPUT_VECTOR_URI: 输出矢量文件路径（可选）
;
; 输出:
;   OUTPUT_RASTER: 输出栅格对象（分类结果）
;   OUTPUT_VECTOR: 输出矢量对象（可选）
;------------------------------------------------------------------------------
  COMPILE_OPT idl2

  ; 获取当前ENVI会话
  e = ENVI(/CURRENT)

  ;----------------------------------------------------------------------------
  ; 1. 参数验证与初始化
  ;----------------------------------------------------------------------------
  ; 验证输入栅格
  IF ~OBJ_VALID(input_raster) THEN BEGIN
    MESSAGE, '输入栅格无效。请确保输入有效的ENVI栅格对象。'
  ENDIF

  ; 设置默认参数
  IF ~KEYWORD_SET(thresholdValue) THEN thresholdValue = 0.0  ; NDWI阈值默认0.0
  IF ~KEYWORD_SET(smoothSize) THEN smoothSize = 5           ; 平滑核默认5
  IF ~KEYWORD_SET(minArea) THEN minArea = 0.05              ; 最小面积默认0.05公顷
  
  ; 确保smoothSize是大于或等于3的奇数
  smoothSize = MAX([3, smoothSize])                         ; 确保最小值为3
  IF smoothSize MOD 2 EQ 0 THEN smoothSize = smoothSize + 1 ; 偶数加1变为奇数
  
  ; 验证输出栅格路径
  IF ~KEYWORD_SET(output_raster_uri) OR output_raster_uri EQ '' THEN BEGIN
    MESSAGE, '必须指定输出栅格URI。'
  ENDIF

  ;----------------------------------------------------------------------------
  ; 2. 计算NDWI指数
  ;    公式: NDWI = (B03 - B08) / (B03 + B08)
  ;    B03: 绿色波段，B08: 近红外波段
  ;----------------------------------------------------------------------------
  ndwiRaster = OBJ_NEW() ; 初始化NDWI栅格变量

  ; 手动方式计算NDWI
  IF ~OBJ_VALID(ndwiRaster) THEN BEGIN
    CATCH, /CANCEL
    
    ; 获取输入影像波段数量
    numBands = input_raster.NBANDS
    
    ; Sentinel-2 Level-2A影像波段顺序：B01,B02,B03,B04,B05,B06,B07,B08,B8A,B09,B10,B11,B12
    b03Index = 2  ; B03绿色波段索引
    b08Index = 7  ; B08近红外波段索引
    
    ; 验证波段数量是否足够
    IF numBands LT 9 THEN BEGIN
      MESSAGE, '输入影像波段数量不足。Sentinel-2 Level-2A影像应包含至少9个波段，以确保B03和B08波段存在。'
    ENDIF
    
    ; 获取B03和B08波段数据
    green = input_raster.GetData(BANDS=b03Index) ; 绿色波段数据
    nir = input_raster.GetData(BANDS=b08Index)   ; 近红外波段数据
    
    ; 初始化NDWI数组
    ndwi = FLTARR(SIZE(green, /DIMENSIONS))
    
    ; 计算NDWI，处理分母为零的情况
    validPixels = WHERE((green + nir) NE 0, count)  ; 获取有效像素索引
    IF count GT 0 THEN BEGIN
      ; 只在有效像素上计算NDWI
      green_valid = green[validPixels]
      nir_valid = nir[validPixels]
      ndwi[validPixels] = (green_valid - nir_valid) / (green_valid + nir_valid)
    ENDIF
    
    ; 无效像素设置为-1.0
    invalidPixels = WHERE((green + nir) EQ 0, count)
    IF count GT 0 THEN ndwi[invalidPixels] = -1.0

    ; 创建临时NDWI栅格
    ndwi_uri = e.GetTemporaryFilename('.dat')
    ndwiRaster = ENVIRaster(ndwi, $    
      URI=ndwi_uri, $    
      SPATIALREF=input_raster.SPATIALREF, $    
      DATA_TYPE=4, $                          ; 浮点型
      INTERLEAVE='BSQ')
    ndwiRaster.Save
  ENDIF

  ;----------------------------------------------------------------------------
  ; 3. 水体分类（基于NDWI阈值）
  ;----------------------------------------------------------------------------
  ColorSliceTask = ENVITask('ColorSliceClassification')
  ColorSliceTask.INPUT_RASTER = ndwiRaster          ; 输入NDWI栅格
  ColorSliceTask.DATA_MINIMUM = thresholdValue      ; NDWI阈值
  ColorSliceTask.NUMBER_OF_RANGES = 1               ; 单范围分类
  ColorSliceTask.EXECUTE                            ; 执行分类任务

  ;----------------------------------------------------------------------------
  ; 4. 分类结果平滑处理
  ;----------------------------------------------------------------------------
  SmoothTask = ENVITask('ClassificationSmoothing')
  SmoothTask.INPUT_RASTER = ColorSliceTask.OUTPUT_RASTER  ; 输入分类结果
  SmoothTask.KERNEL_SIZE = smoothSize                     ; 平滑核大小
  SmoothTask.EXECUTE                                      ; 执行平滑任务

  ;----------------------------------------------------------------------------
  ; 5. 分类结果聚合（去除小面积水体）
  ;----------------------------------------------------------------------------
  AggregationTask = ENVITask('ClassificationAggregation')

  ; 计算像素面积（平方米）
  ref = input_raster.SPATIALREF
  IF OBJ_VALID(ref) THEN BEGIN
    IF OBJ_HASPROPERTY(ref, 'PIXEL_SIZE') THEN BEGIN
      px = ref.PIXEL_SIZE[0:1]
    ENDIF ELSE IF OBJ_HASPROPERTY(ref, 'PIXELSIZE') THEN BEGIN
      px = ref.PIXELSIZE[0:1]
    ENDIF ELSE BEGIN
      px = [10.0, 10.0]  ; 默认10米分辨率
    ENDELSE
  ENDIF ELSE BEGIN
    px = [10.0, 10.0]    ; 默认10米分辨率
  ENDELSE
  pixel_area_m2 = ABS(px[0] * px[1])  ; 单个像素面积（平方米）
  min_pixels = MAX([9L, CEIL(minArea * 10000.0 / pixel_area_m2)])  ; 最小像素数量

  AggregationTask.INPUT_RASTER = SmoothTask.OUTPUT_RASTER  ; 输入平滑后结果
  AggregationTask.MINIMUM_SIZE = min_pixels                ; 最小聚合面积
  temp_class_uri = e.GetTemporaryFilename('.dat')          ; 临时输出路径
  AggregationTask.OUTPUT_RASTER_URI = temp_class_uri       ; 设置临时输出
  AggregationTask.EXECUTE                                  ; 执行聚合任务

  ;----------------------------------------------------------------------------
  ; 6. 创建最终水体栅格并设置分类元数据
  ;----------------------------------------------------------------------------
  ; 读取临时聚合结果
  tempRaster = e.OpenRaster(temp_class_uri)
  waterData = tempRaster.GetData()         ; 获取水体数据
  spatialRef = tempRaster.SPATIALREF       ; 获取空间参考
  tempRaster.Close                         ; 关闭临时栅格

  ; 创建最终水体栅格
  waterRaster = ENVIRaster(waterData, $
    URI=output_raster_uri, $               ; 输出路径
    SPATIALREF=spatialRef, $               ; 空间参考
    DATA_TYPE='byte', $                    ; 字节型数据
    INTERLEAVE='BSQ')                      ; BSQ interleaving

  ; 设置分类元数据
  meta = waterRaster.METADATA
  meta.AddItem, 'classes', 2                               ; 2个类别
  meta.AddItem, 'class names', ['Background', 'Water']     ; 类别名称
  meta.AddItem, 'class lookup', [[0,0,0],[0,0,255]]        ; 颜色映射（背景：黑色，水体：蓝色）
  meta.AddItem, 'data ignore value', 0                     ; 忽略值为0

  ; 保存最终栅格结果
  waterRaster.Save

  ;----------------------------------------------------------------------------
  ; 7. 清理临时文件
  ;----------------------------------------------------------------------------
  ; 删除分类聚合临时文件
  FILE_DELETE, temp_class_uri, /ALLOW_NONEXISTENT, /QUIET
  hdr_file = temp_class_uri + '.hdr'
  FILE_DELETE, hdr_file, /ALLOW_NONEXISTENT, /QUIET
  
  ; 删除NDWI计算临时文件
  IF N_ELEMENTS(ndwi_uri) GT 0 THEN BEGIN
    FILE_DELETE, ndwi_uri, /ALLOW_NONEXISTENT, /QUIET
    ndwi_hdr_file = ndwi_uri + '.hdr'
    FILE_DELETE, ndwi_hdr_file, /ALLOW_NONEXISTENT, /QUIET
  ENDIF

  ;----------------------------------------------------------------------------
  ; 8. （可选）转换为矢量格式
  ;----------------------------------------------------------------------------
  IF KEYWORD_SET(output_vector_uri) AND output_vector_uri NE '' THEN BEGIN
    vecTask = ENVITask('ClassificationToShapefile')
    vecTask.INPUT_RASTER = waterRaster           ; 输入水体栅格
    vecTask.EXPORT_CLASSES = 'Water'             ; 仅导出水体类别
    vecTask.OUTPUT_VECTOR_URI = output_vector_uri ; 输出矢量路径
    vecTask.EXECUTE                              ; 执行转换任务
  ENDIF

  ;----------------------------------------------------------------------------
  ; 9. 资源释放与输出设置
  ;----------------------------------------------------------------------------
  ; 释放NDWI栅格资源
  IF OBJ_VALID(ndwiRaster) THEN OBJ_DESTROY, ndwiRaster

  ; 设置输出参数（ENVITaskFromProcedure要求）
  OUTPUT_RASTER = waterRaster
  IF KEYWORD_SET(output_vector_uri) AND output_vector_uri NE '' THEN BEGIN
    OUTPUT_VECTOR = vecTask.OUTPUT_VECTOR
  ENDIF

END