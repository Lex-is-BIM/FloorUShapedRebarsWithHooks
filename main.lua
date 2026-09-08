-- Перекрытие: двойная сетка с синхронизированными П-образными стержнями

function SetStyleParameterStates(parameters)
    local values = parameters:GetParameterValues()

    local useEdgeReinforcement = values.General.UseEdgeReinforcement
    parameters:GetParameterGroup("EdgeReinforcement"):SetVisible(useEdgeReinforcement ~= "none")

    local useMeshSupports = values.General.UseMeshSupports
    parameters:GetParameterGroup("MeshSupports"):SetVisible(useMeshSupports)
end


-- Диаметр и радиус стержня по его стилю

function GetRebarDiameter(rebarStyleId)
    local style = GetRebarStyle(rebarStyleId)
    local params = style:GetParameterValues()
    return params.Diameter
end

function GetRebarRadius(rebarStyleId)
    return GetRebarDiameter(rebarStyleId) / 2
end


-- Смещение для равномерной раскладки: защитный слой торца + свободный конец (25 мм) + радиус стержня

function GetUniformDisplacement(styleParameters, rebarStyleId)
    local clearCover = styleParameters.ClearCover
    local radius = GetRebarRadius(rebarStyleId)
    local freeEnd = 25
    local endCover = clearCover.Side
    return endCover + freeEnd + radius
end


-- Создание ряда стержней с учётом типа раскладки и марки

function CreateRebarRow(styleParameters, rebarStyleId, step, layoutMode, mark)
    local layout
    if layoutMode == "Uniform" then
        local displacement = GetUniformDisplacement(styleParameters, rebarStyleId)
        layout = RebarRowUniformLayout(step, displacement)
    else
        layout = RebarRowEdgeProtectionLayout(step)
    end
    local row = RebarRowParameters(rebarStyleId, layout)
    row.Mark = mark
    return row
end




-- Создание одной сетки (верхней или нижней) с заданным порядком слоёв

function createMesh(styleParameters, rowsOrder)
    local general = styleParameters.General
    local layoutMode = general.LayoutMode or "EdgeProtection"

    local longitudinalRow = CreateRebarRow(
        styleParameters,
        general.LongitudinalRebarStyleId,
        general.LongitudinalStep,
        layoutMode,
        general.LongitudinalRebarMark
    )

    local transverseRow = CreateRebarRow(
        styleParameters,
        general.TransverseRebarStyleId,
        general.TransverseStep,
        layoutMode,
        general.TransverseRebarMark
    )

    local mesh = ReinforcingMeshParameters(longitudinalRow, transverseRow)
    if rowsOrder == "longitudinal" then
        mesh.RowsOrder = ReinforcingMeshRowsOrder.LongitudinalInFront
    else
        mesh.RowsOrder = ReinforcingMeshRowsOrder.TransverseInFront
    end
    
    -- Минимальная длина стержня
    mesh.MinRebarLength = general.MinRebarLength
    
    return mesh
end

-- Объединение верхней и нижней сеток в двойную

function meshParameters(styleParameters)
    local general = styleParameters.General
    local topMesh = createMesh(styleParameters, general.TopMeshRowsOrder)
    local bottomMesh = createMesh(styleParameters, general.BottomMeshRowsOrder)
    return DoubleReinforcingMeshParameters(topMesh, bottomMesh)
end


-- П-образные стержни для усиления торцов и проёмов, синхронизированные с основной арматурой

function createEdgeReinforcement(styleParameters)
    local mode = styleParameters.General.UseEdgeReinforcement
    if mode == "none" then
        return nil
    end

    local params = styleParameters.EdgeReinforcement

    local uShaped = UShapedRebarParameters(
        params.RebarStyleId,
        1,
        params.LeftLegLength,
        params.RightLegLength
    )
    uShaped.BendingFactor = params.BendingFactor
    uShaped.Mark = params.EdgeRebarMark

    local placeBeforeRebar = params.PositionRelativeToRebar == "before"
    local layout = EdgeReinforcementRebarSyncLayout(placeBeforeRebar)

    local selectors = {}
    if mode == "all" or mode == "contour" then
        table.insert(selectors, ObjectSideSelector(FloorSide.Side))
    end
    if mode == "all" or mode == "openings" then
        table.insert(selectors, VoidingSelector(ModelObjectType.Hole))
        table.insert(selectors, VoidingSelector(ModelObjectType.Opening))
    end

    return EdgeReinforcementParameters(uShaped, layout, selectors)
end


-- Фиксаторы (поддержки) для сетки с возможностью шахматного порядка

function createSupports(styleParameters)
    local params = styleParameters.MeshSupports

    local chair = RebarChairParameters(
        params.RebarStyleId,
        params.BaseLength,
        params.LegLength,
        1
    )
    chair.BendingFactor = params.BendingFactor
    chair.Mark = params.SupportRebarMark

    local layout = ReinforcingMeshSupportsDistanceLayout(
        params.HorizontalStep,
        params.VerticalStep
    )

    if params.UseChessOrder then
        layout.Displacements = {0, params.HorizontalStep / 2}
    end

    return ReinforcingMeshSupportsParameters(chair, layout)
end


-- Основная точка входа: создание армирования перекрытия

function CreateObjectReinforcement(object, styleParameters)
    local clearCoverRules = {
        { ObjectSideSelector(FloorSide.Top), styleParameters.ClearCover.Top },
        { ObjectSideSelector(FloorSide.Bottom), styleParameters.ClearCover.Bottom },
        { ObjectSideSelector(FloorSide.Side), styleParameters.ClearCover.Side },
        { VoidingSelector(ModelObjectType.Hole), styleParameters.ClearCover.OpeningCover },
        { VoidingSelector(ModelObjectType.Opening), styleParameters.ClearCover.OpeningCover }
    }

    local meshParams = meshParameters(styleParameters)

    if styleParameters.General.UseMeshSupports then
        meshParams.Supports = createSupports(styleParameters)
    end

    return CreateDoubleReinforcingMeshInBaseLayer(
        object,
        clearCoverRules,
        meshParams,
        createEdgeReinforcement(styleParameters)
    )
end